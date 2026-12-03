part of 'reader.dart';

bool _shouldBlockComment(Comment comment) {
  var blockedWords = (appdata.settings["blockedCommentWords"] as List?) ?? [];
  if (blockedWords.isEmpty) return false;

  var content = comment.content.toLowerCase();
  for (var word in blockedWords) {
    // 空串会 contains 恒真，整页评论被吞掉；历史数据里可能残留，跳过。
    final w = word.toString().trim().toLowerCase();
    if (w.isEmpty) continue;
    if (content.contains(w)) {
      return true;
    }
  }
  return false;
}

class ChapterCommentsPage extends StatefulWidget {
  const ChapterCommentsPage({
    super.key,
    required this.comicId,
    required this.epId,
    required this.source,
    required this.comicTitle,
    required this.chapterTitle,
    this.replyComment,
  });

  final String comicId;
  final String epId;
  final ComicSource source;
  final String comicTitle;
  final String chapterTitle;
  final Comment? replyComment;

  @override
  State<ChapterCommentsPage> createState() => _ChapterCommentsPageState();
}

class _ChapterCommentsPageState extends State<ChapterCommentsPage> {
  bool _loading = true;
  List<Comment>? _comments;
  String? _error;
  int _page = 1;
  int? maxPage;
  var controller = TextEditingController();
  bool sending = false;
  bool _isLoadingMore = false;

  @override
  void initState() {
    super.initState();
    firstLoad();
  }

  void firstLoad() async {
    // A thrown exception (as opposed to a returned error) used to leave
    // `_loading` stuck at true forever, showing nothing but a spinner with no
    // way back — not even the error page.
    try {
      await _doFirstLoad();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _doFirstLoad() async {
    var res = await widget.source.chapterCommentsLoader!(
      widget.comicId,
      widget.epId,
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
    Res<List<Comment>> res;
    // loader 直接抛异常时，不兜底会让 _isLoadingMore 永远为 true，
    // 之后再也不会加载下一页（底部永久转圈）。
    try {
      res = await widget.source.chapterCommentsLoader!(
        widget.comicId,
        widget.epId,
        _page + 1,
        widget.replyComment?.id,
      );
    } catch (e) {
      _isLoadingMore = false;
      if (!mounted) return;
      context.showMessage(message: friendlyError(e));
      return;
    }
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
      appBar: Appbar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Chapter Comments".tl,
              style: TextStyle(fontSize: kcSectionTitle),
            ),
            Text(widget.chapterTitle, style: TextStyle(fontSize: kcCaption)),
          ],
        ),
        style: AppbarStyle.shadow,
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const KcPageLoading();
    } else if (_error != null) {
      return NetworkError(
        message: _error!,
        retry: () {
          // Clearing `_error` *and* reloading is required: the `_loading`
          // branch above renders a plain spinner and never triggers a fetch,
          // so retrying without this would spin forever.
          setState(() {
            _loading = true;
            _error = null;
          });
          firstLoad();
        },
        withAppbar: false,
      );
    } else if (_comments!.isEmpty && widget.replyComment == null) {
      // 空评论：嵌版有这个分支，主页面漏了 —— 原来渲染一个只有占位行的
      // ListView，页面空白且无提示。
      return Center(
        child: Text("No comments yet".tl, style: TextStyle(fontSize: kcBody)),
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
                            _ChapterCommentTile(
                              comment: widget.replyComment!,
                              source: widget.source,
                              comicId: widget.comicId,
                              epId: widget.epId,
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

                    return _ChapterCommentTile(
                      comment: _comments![index],
                      source: widget.source,
                      comicId: widget.comicId,
                      epId: widget.epId,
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
    if (widget.source.sendChapterCommentFunc == null) {
      return const SizedBox(height: 0);
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: kcSpaceSm, horizontal: kcSpaceSm),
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
                  Res<bool> b;
                  // 发送抛异常时复位 sending，否则发送按钮永久转圈。
                  try {
                    b = await widget.source.sendChapterCommentFunc!(
                      widget.comicId,
                      widget.epId,
                      controller.text,
                      widget.replyComment?.id,
                    );
                  } catch (e) {
                    if (!mounted) return;
                    setState(() {
                      sending = false;
                    });
                    context.showMessage(message: friendlyError(e));
                    return;
                  }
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
                    // Must actually refetch: nothing else reloads comments
                    // after initState, so the panel would spin forever.
                    firstLoad();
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

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}

class _ChapterCommentTile extends StatefulWidget {
  const _ChapterCommentTile({
    required this.comment,
    required this.source,
    required this.comicId,
    required this.epId,
    required this.showAvatar,
    this.showActions = true,
  });

  final Comment comment;
  final ComicSource source;
  final String comicId;
  final String epId;
  final bool showAvatar;
  final bool showActions;

  @override
  State<_ChapterCommentTile> createState() => _ChapterCommentTileState();
}

class _ChapterCommentTileState extends State<_ChapterCommentTile> {
  @override
  void initState() {
    likes = widget.comment.score ?? 0;
    isLiked = widget.comment.isLiked ?? false;
    voteStatus = widget.comment.voteStatus;
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: kcSpaceSm, horizontal: kcSpaceLg),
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
          // Only show reply button if comment has both id and replyCount
          if (widget.comment.replyCount != null && widget.comment.id != null)
            buildReply(),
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
          var parentState = context
              .findAncestorStateOfType<_ChapterCommentsPageState>();
          final theme = Theme.of(context);
          final replyPage = ChapterCommentsPage(
            comicId: widget.comicId,
            epId: widget.epId,
            source: widget.source,
            comicTitle: parentState?.widget.comicTitle ?? '',
            chapterTitle: parentState?.widget.chapterTitle ?? '',
            replyComment: widget.comment,
          );
          // 沿用当前暗色毛玻璃面板主题，避免在暗色阅读器中弹出浅色抽屉闪白。
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            barrierColor: Colors.black54,
            builder: (sheetCtx) {
              final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
              final maxH = MediaQuery.sizeOf(sheetCtx).height - bottomInset;
              final targetH = (MediaQuery.sizeOf(sheetCtx).height * 0.78)
                  .clamp(220.0, maxH.clamp(220.0, double.infinity));
              return Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: SizedBox(
                  height: targetH,
                  child: MediaQuery.removePadding(
                    context: sheetCtx,
                    removeTop: true,
                    child: Theme(
                      data: theme,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(kcSurfaceRadius),
                        ),
                        child: Container(
                          color: kcReaderHudBg.withValues(alpha: 0.96),
                          child: replyPage,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const KcIcon(Symbols.chat_bubble_rounded, size: 16),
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
          // likeCommentFunc 返回 Res<int?>（点赞后的最新计数）。
          Res<int?> res;
          // 点赞抛异常时复位 isLiking，否则该行永久转圈。
          try {
            res = await widget.source.likeCommentFunc!(
              widget.comicId,
              widget.epId,
              widget.comment.id ?? '',
              !isLiked,
            );
          } catch (e) {
            if (!mounted) return;
            setState(() {
              isLiking = false;
            });
            context.showMessage(message: friendlyError(e));
            return;
          }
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
    // voteCommentFunc 返回 Res<int?>（投票后的最新分数）。
    Res<int?> res;
    // 投票抛异常时复位 spinner 标志，否则该按钮永久转圈。
    try {
      res = await widget.source.voteCommentFunc!(
        widget.comicId,
        widget.epId,
        widget.comment.id ?? '',
        isUp,
        isCancel,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        isVotingUp = false;
        isVotingDown = false;
      });
      context.showMessage(message: friendlyError(e));
      return;
    }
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

/// Embedded chapter comments page for displaying at end of chapter in gallery mode.
class _EmbeddedChapterCommentsPage extends StatefulWidget {
  const _EmbeddedChapterCommentsPage({
    required this.comicId,
    required this.epId,
    required this.source,
    required this.comicTitle,
    required this.chapterTitle,
  });

  final String comicId;
  final String epId;
  final ComicSource source;
  final String comicTitle;
  final String chapterTitle;

  @override
  State<_EmbeddedChapterCommentsPage> createState() =>
      _EmbeddedChapterCommentsPageState();
}

class _EmbeddedChapterCommentsPageState
    extends State<_EmbeddedChapterCommentsPage> {
  bool _loading = true;
  List<Comment>? _comments;
  String? _error;
  int _page = 1;
  int? maxPage;
  var textController = TextEditingController();
  bool sending = false;
  bool _isLoadingMore = false;
  ScrollController? _scrollController;

  @override
  void initState() {
    super.initState();
    firstLoad();
  }

  @override
  void dispose() {
    textController.dispose();
    _scrollController?.dispose();
    super.dispose();
  }

  void firstLoad() async {
    // Same guard as the non-embedded variant: a thrown exception must not
    // strand `_loading` at true forever.
    try {
      await _doFirstLoad();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _doFirstLoad() async {
    var res = await widget.source.chapterCommentsLoader!(
      widget.comicId,
      widget.epId,
      1,
      null,
    );
    if (res.error) {
      if (mounted) {
        setState(() {
          _error = res.errorMessage;
          _loading = false;
        });
      }
    } else if (mounted) {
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
    Res<List<Comment>> res;
    // 同主页面：异常必须兜住复位 _isLoadingMore，否则分页永久失效。
    try {
      res = await widget.source.chapterCommentsLoader!(
        widget.comicId,
        widget.epId,
        _page + 1,
        null,
      );
    } catch (e) {
      _isLoadingMore = false;
      if (mounted) {
        context.showMessage(message: friendlyError(e));
      }
      return;
    }
    if (res.error) {
      if (mounted) {
        context.showMessage(
          message: friendlyError(res.errorMessage ?? "Unknown Error".tl),
        );
      }
    } else if (mounted) {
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
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      color: context.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildBody()),
            _buildBottom(),
            SizedBox(height: bottomInset),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm, vertical: kcSpaceSm),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: KcIcon(Symbols.chevron_left_rounded, size: 18),
            onPressed: () {
              Navigator.of(context).pop();
            },
            tooltip: "Exit".tl,
          ),
          const SizedBox(width: 4),
          KcIcon(Symbols.chat_bubble_rounded, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Chapter Comments".tl,
                  style: TextStyle(fontSize: kcSectionTitle),
                ),
                Text(
                  widget.chapterTitle,
                  style: TextStyle(fontSize: kcCaption),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const KcPageLoading();
    } else if (_error != null) {
      return NetworkError(
        message: _error!,
        retry: () {
          setState(() {
            _loading = true;
            _error = null;
          });
          firstLoad();
        },
        withAppbar: false,
      );
    } else if (_comments == null || _comments!.isEmpty) {
      return Center(
        child: Text("No comments yet".tl, style: TextStyle(fontSize: kcBody)),
      );
    } else {
      var showAvatar = _comments!.any((e) => e.avatar != null);
      return _buildCommentsList(showAvatar);
    }
  }

  Widget _buildCommentsList(bool showAvatar) {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final crossAxisCount = isLandscape ? 2 : 1;
    _scrollController ??= ScrollController();

    return Scrollbar(
      controller: _scrollController!,
      thumbVisibility: true,
      thickness: 8,
      child: MasonryGridView.count(
        controller: _scrollController!,
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 0,
        crossAxisSpacing: 0,
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm),
        itemCount: _comments!.length + 1,
        itemBuilder: (context, index) {
          if (index == _comments!.length) {
            if (_page < (maxPage ?? _page + 1)) {
              loadMore();
              return const ListLoadingIndicator();
            } else {
              return const SizedBox();
            }
          }
          return _ChapterCommentTile(
            comment: _comments![index],
            source: widget.source,
            comicId: widget.comicId,
            epId: widget.epId,
            showAvatar: showAvatar,
          );
        },
      ),
    );
  }

  Widget _buildBottom() {
    if (widget.source.sendChapterCommentFunc == null) {
      return const SizedBox(height: 0);
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: kcSpaceSm, horizontal: kcSpaceSm),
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
                controller: textController,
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
                  if (textController.text.isEmpty) {
                    return;
                  }
                  setState(() {
                    sending = true;
                  });
                  Res<bool> b;
                  // 同主页面：异常必须复位 sending，否则发送按钮永久转圈。
                  try {
                    b = await widget.source.sendChapterCommentFunc!(
                      widget.comicId,
                      widget.epId,
                      textController.text,
                      null,
                    );
                  } catch (e) {
                    if (!mounted) return;
                    setState(() {
                      sending = false;
                    });
                    context.showMessage(message: friendlyError(e));
                    return;
                  }
                  if (!mounted) return;
                  if (!b.error) {
                    textController.text = "";
                    setState(() {
                      sending = false;
                      _loading = true;
                      _comments?.clear();
                      _page = 1;
                      maxPage = null;
                    });
                    // Nothing else refetches after initState — without this
                    // the embedded panel spins forever right after posting.
                    firstLoad();
                  } else {
                    if (mounted) {
                      context.showMessage(
                        message: friendlyError(b.errorMessage ?? "Error".tl),
                      );
                    }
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
