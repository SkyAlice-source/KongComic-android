part of 'comic_page.dart';

List<String> _lowerBlockedWords = const [];

void _ensureBlockedWordsCache() {
  final words = appdata.settings["blockedCommentWords"] as List?;
  if (words == null || words.isEmpty) {
    _lowerBlockedWords = const [];
    return;
  }
  _lowerBlockedWords = words.map((w) => w.toString().toLowerCase()).toList();
}

bool _shouldBlockComment(Comment comment) {
  _ensureBlockedWordsCache();
  if (_lowerBlockedWords.isEmpty) return false;
  var content = comment.content.toLowerCase();
  for (var word in _lowerBlockedWords) {
    if (content.contains(word)) {
      return true;
    }
  }
  return false;
}

class CommentsPage extends StatefulWidget {
  const CommentsPage({
    super.key,
    required this.data,
    required this.source,
    this.replyComment,
  });

  final ComicDetails data;

  final ComicSource source;

  final Comment? replyComment;

  @override
  State<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends State<CommentsPage> {
  bool _loading = true;
  List<Comment>? _comments;
  String? _error;
  int _page = 1;
  int? maxPage;
  var controller = TextEditingController();
  bool sending = false;
  bool _isLoadingMore = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void firstLoad() async {
    var res = await widget.source.commentsLoader!(
      widget.data.comicId,
      widget.data.subId,
      1,
      widget.replyComment?.id,
    );
    if (!mounted) return;
    if (res.error) {
      setState(() {
        _error = res.errorMessage;
        _loading = false;
      });
    } else {
      var filteredComments = res.data
          .where((c) => !_shouldBlockComment(c))
          .toList();
      setState(() {
        _comments = filteredComments;
        _loading = false;
        maxPage = res.subData;
      });
    }
  }

  void loadMore() async {
    if (_isLoadingMore) return;
    _isLoadingMore = true;
    var res = await widget.source.commentsLoader!(
      widget.data.comicId,
      widget.data.subId,
      _page + 1,
      widget.replyComment?.id,
    );
    if (!mounted) {
      _isLoadingMore = false;
      return;
    }
    if (res.error) {
      context.showMessage(
        message: friendlyError(res.errorMessage ?? "Unknown Error".tl),
      );
    } else {
      var filteredComments = res.data
          .where((c) => !_shouldBlockComment(c))
          .toList();
      setState(() {
        _comments!.addAll(filteredComments);
        _page++;
        if (maxPage == null && res.data.isEmpty) {
          maxPage = _page;
        }
      });
    }
    _isLoadingMore = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 默认 resizeToAvoidBottomInset=true：键盘弹起时 Scaffold 会把 body
      // 顶到 IME 之上，底部输入条与「发送」才可点。此前显式设 false 又没补
      // viewInsets，评论页完全无法输入。
      appBar: Appbar(title: Text("Comments".tl), style: AppbarStyle.shadow),
      body: buildBody(context),
    );
  }

  Widget buildBody(BuildContext context) {
    if (_loading) {
      firstLoad();
      return const KcPageLoading();
    } else if (_error != null) {
      return NetworkError(
        message: friendlyError(_error!),
        retry: () {
          setState(() {
            _loading = true;
          });
        },
        withAppbar: false,
      );
    } else {
      var showAvatar =
          _comments!.any((e) {
            return e.avatar != null;
          }) ||
          (widget.replyComment?.avatar != null);
      return Column(
        children: [
          Expanded(
            child: SmoothScrollProvider(
              builder: (context, controller, physics) {
                return ListView.builder(
                  controller: controller,
                  physics: physics,
                  primary: false,
                  padding: EdgeInsets.zero,
                  itemCount: _comments!.length + 2,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      if (widget.replyComment != null) {
                        return Column(
                          children: [
                            _CommentTile(
                              comment: widget.replyComment!,
                              source: widget.source,
                              comic: widget.data,
                              showAvatar: showAvatar,
                              showActions: false,
                            ),
                            const SizedBox(height: 8),
                            Container(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.all(kcSpaceLg),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(
                                    color: context.colorScheme.outlineVariant,
                                    width: 0.6,
                                  ),
                                ),
                              ),
                              child: Text(
                                "Replies".tl,
                                style: TextStyle(fontSize: kcSectionTitle),
                              ),
                            ),
                          ],
                        );
                      } else {
                        return const SizedBox();
                      }
                    }
                    index--;

                    if (index == _comments!.length) {
                      if (_page < (maxPage ?? _page + 1)) {
                        loadMore();
                        return const ListLoadingIndicator();
                      } else {
                        return const SizedBox();
                      }
                    }

                    return _CommentTile(
                      comment: _comments![index],
                      source: widget.source,
                      comic: widget.data,
                      showAvatar: showAvatar,
                    );
                  },
                );
              },
            ),
          ),
          buildBottom(context),
        ],
      );
    }
  }

  Widget buildBottom(BuildContext context) {
    if (widget.source.sendCommentFunc == null) {
      return const SizedBox(height: 0);
    }
    // 底部系统手势条 / 导航栏留白放进 Container 自己的 padding，留白区域
    // 仍是同一块 surface 底色，不会露出一条异色边。键盘由 Scaffold 顶起，
    // viewInsets 不参与这里；viewPadding 不随 IME 变化，两者不会重复叠加。
    final bottomSafe = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      padding: EdgeInsets.only(
        left: kcSpaceSm,
        top: kcSpaceSm,
        right: kcSpaceSm,
        bottom: kcSpaceSm + bottomSafe,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: Material(
        color: context.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(kcRadius24),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  hintText: "Comment".tl,
                ),
                minLines: 1,
                maxLines: 5,
              ),
            ),
            if (sending)
              const Padding(
                padding: EdgeInsets.all(kcSpaceSm),
                child: KcInlineSpinner(size: 20),
              )
            else
              IconButton(
                tooltip: "Send".tl,
                onPressed: () async {
                  if (controller.text.isEmpty) {
                    return;
                  }
                  setState(() {
                    sending = true;
                  });
                  var b = await widget.source.sendCommentFunc!(
                    widget.data.comicId,
                    widget.data.subId,
                    controller.text,
                    widget.replyComment?.id,
                  );
                  if (!mounted) return;
                  if (!b.error) {
                    controller.text = "";
                    setState(() {
                      sending = false;
                      _loading = true;
                      _comments?.clear();
                      _page = 1;
                      maxPage = null;
                    });
                  } else {
                    context.showMessage(
                      message: friendlyError(b.errorMessage ?? "Error".tl),
                    );
                    setState(() {
                      sending = false;
                    });
                  }
                },
                icon: KcIcon(Symbols.send_rounded, size: 18, color: Theme.of(context).colorScheme.secondary),
              ),
          ],
        ).paddingLeft(16).paddingRight(4),
      ),
    );
  }
}

class _CommentTile extends StatefulWidget {
  const _CommentTile({
    required this.comment,
    required this.source,
    required this.comic,
    required this.showAvatar,
    this.showActions = true,
  });

  final Comment comment;

  final ComicSource source;

  final ComicDetails comic;

  final bool showAvatar;

  final bool showActions;

  @override
  State<_CommentTile> createState() => _CommentTileState();
}

class _CommentTileState extends State<_CommentTile> {
  @override
  void initState() {
    likes = widget.comment.score ?? 0;
    isLiked = widget.comment.isLiked ?? false;
    voteStatus = widget.comment.voteStatus;
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: kcSpaceLg,
        vertical: kcSpaceXs,
      ),
      padding: const EdgeInsets.all(kcSpaceMd),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(kcRadius16),
        boxShadow: kcClashChipShadow(context),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showAvatar)
            Container(
              width: 36,
              height: 36,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kcRadius18),
                color: Theme.of(context).colorScheme.secondaryContainer,
              ),
              child:
                  (widget.comment.avatar == null ||
                      widget.comment.avatar!.isEmpty)
                  ? null
                  : AnimatedImage(
                      image: CachedImageProvider(
                        widget.comment.avatar!,
                        sourceKey: widget.source.key,
                      ),
                    ),
            ).paddingRight(8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.comment.userName, style: ts.bold),
                if (widget.comment.time != null)
                  Text(
                    widget.comment.time!,
                    style: TextStyle(fontSize: kcCaption),
                  ),
                const SizedBox(height: 4),
                _CommentContent(text: widget.comment.content),
                buildActions(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildActions() {
    if (!widget.showActions) {
      return const SizedBox();
    }
    if (widget.comment.score == null && widget.comment.replyCount == null) {
      return const SizedBox();
    }
    return SizedBox(
      height: 36,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (widget.comment.score != null &&
              widget.source.voteCommentFunc != null)
            buildVote(),
          if (widget.comment.score != null &&
              widget.source.likeCommentFunc != null)
            buildLike(),
          if (widget.comment.replyCount != null) buildReply(),
        ],
      ),
    ).paddingTop(8);
  }

  Widget buildReply() {
    return Container(
      margin: const EdgeInsets.only(left: kcSpaceSm),
      decoration: BoxDecoration(
        border: Border.all(
          color: kcHairlineColor(context),
          width: kcHairline,
        ),
        borderRadius: BorderRadius.circular(kcRadius16),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(kcRadius16),
        onTap: () {
          showSideBar(
            context,
            CommentsPage(
              data: widget.comic,
              source: widget.source,
              replyComment: widget.comment,
            ),
            showBarrier: false,
          );
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KcIcon(Symbols.chat_bubble_rounded, size: 16),
            const SizedBox(width: 8),
            Text(widget.comment.replyCount.toString()),
          ],
        ).padding(const EdgeInsets.symmetric(horizontal: kcSpaceMd, vertical: kcSpaceXs)),
      ),
    );
  }

  bool isLiking = false;

  bool isLiked = false;

  var likes = 0;

  Widget buildLike() {
    return Container(
      margin: const EdgeInsets.only(left: kcSpaceSm),
      decoration: BoxDecoration(
        border: Border.all(
          color: kcHairlineColor(context),
          width: kcHairline,
        ),
        borderRadius: BorderRadius.circular(kcRadius16),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(kcRadius16),
        onTap: () async {
          if (isLiking) return;
          setState(() {
            isLiking = true;
          });
          var res = await widget.source.likeCommentFunc!(
            widget.comic.comicId,
            widget.comic.subId,
            widget.comment.id!,
            !isLiked,
          );
          if (!mounted) return;
          if (res.success) {
            isLiked = !isLiked;
            likes += isLiked ? 1 : -1;
          } else {
            context.showMessage(
              message: friendlyError(res.errorMessage ?? "Error".tl),
            );
          }
          setState(() {
            isLiking = false;
          });
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLiking)
              const KcInlineSpinner(size: 16)
            else if (isLiked)
              KcIcon(Symbols.favorite_rounded, size: 16, color: kcBrandAdaptive(context))
            else
              KcIcon(Symbols.favorite_rounded, size: 16),
            const SizedBox(width: 8),
            Text(likes.toString()),
          ],
        ).padding(const EdgeInsets.symmetric(horizontal: kcSpaceMd, vertical: kcSpaceXs)),
      ),
    );
  }

  int? voteStatus;

  bool isVotingUp = false;

  bool isVotingDown = false;

  void vote(bool isUp) async {
    if (isVotingUp || isVotingDown) return;
    setState(() {
      if (isUp) {
        isVotingUp = true;
      } else {
        isVotingDown = true;
      }
    });
    var isCancel = (isUp && voteStatus == 1) || (!isUp && voteStatus == -1);
    var res = await widget.source.voteCommentFunc!(
      widget.comic.comicId,
      widget.comic.subId,
      widget.comment.id!,
      isUp,
      isCancel,
    );
    if (!mounted) return;
    if (res.success) {
      if (isCancel) {
        voteStatus = 0;
      } else {
        if (isUp) {
          voteStatus = 1;
        } else {
          voteStatus = -1;
        }
      }
      widget.comment.voteStatus = voteStatus;
      widget.comment.score = res.data ?? widget.comment.score;
    } else {
      context.showMessage(
        message: friendlyError(res.errorMessage ?? "Error".tl),
      );
    }
    setState(() {
      isVotingUp = false;
      isVotingDown = false;
    });
  }

  Widget buildVote() {
    var upColor = context.colorScheme.outline;
    if (voteStatus == 1) {
      upColor = kcBrandAdaptive(context);
    }
    var downColor = context.colorScheme.outline;
    if (voteStatus == -1) {
      downColor = kcInfoColor(context);
    }

    return Container(
      margin: const EdgeInsets.only(left: kcSpaceSm),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kcRadius16),
        border: Border.all(
          color: kcHairlineColor(context),
          width: kcHairline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Button.icon(
            isLoading: isVotingUp,
            icon: KcIcon(Symbols.keyboard_arrow_up_rounded, size: 18),
            size: 18,
            color: upColor,
            onPressed: () => vote(true),
          ),
          const SizedBox(width: 4),
          Text(widget.comment.score.toString()),
          const SizedBox(width: 4),
          Button.icon(
            isLoading: isVotingDown,
            icon: KcIcon(Symbols.keyboard_arrow_down_rounded, size: 18),
            size: 18,
            color: downColor,
            onPressed: () => vote(false),
          ),
        ],
      ),
    );
  }
}

class _CommentContent extends StatelessWidget {
  const _CommentContent({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (!text.contains('<') && !text.contains('http')) {
      return SelectableText(text);
    } else {
      return RichCommentContent(text: text);
    }
  }
}
