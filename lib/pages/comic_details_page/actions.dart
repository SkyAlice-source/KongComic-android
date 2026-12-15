part of 'comic_page.dart';

abstract mixin class _ComicPageActions {
  void update();

  ComicDetails get comic;

  /// 详情页停留期间源可能被停用/卸载/重载，此时 [ComicSource.find] 返回
  /// null。依赖源的操作统一走 [_requireSource]，不要再用空断言。
  ComicSource? get comicSource => ComicSource.find(comic.sourceKey);

  ComicSource? _requireSource() {
    var source = comicSource;
    if (source == null) {
      App.rootContext.showMessage(message: "Comic source not found".tl);
    }
    return source;
  }

  History? get history;

  bool isLiking = false;

  bool isLiked = false;

  void likeOrUnlike() async {
    if (isLiking) return;
    final likeOrUnlikeComic = _requireSource()?.likeOrUnlikeComic;
    if (likeOrUnlikeComic == null) return;
    isLiking = true;
    update();
    var res = await likeOrUnlikeComic(comic.id, isLiked);
    if (res.error) {
      App.rootContext.showMessage(
        message: friendlySourceError(res.errorMessage),
      );
    } else {
      isLiked = !isLiked;
    }
    isLiking = false;
    update();
  }

  /// whether the comic is added to local favorite
  bool isAddToLocalFav = false;

  /// whether the comic is favorite on the server
  bool isFavorite = false;

  FavoriteItem _toFavoriteItem() {
    var tags = <String>[];
    for (var e in comic.tags.entries) {
      tags.addAll(e.value.map((tag) => '${e.key}:$tag'));
    }
    return FavoriteItem(
      id: comic.id,
      name: comic.title,
      coverPath: comic.cover,
      author: comic.subTitle ?? comic.uploader ?? '',
      type: comic.comicType,
      tags: tags,
    );
  }

  void openFavPanel() {
    // 改用居中对话框（与收藏页文件夹选择器同源），不再走 showSideBar 右滑抽屉。
    // 详情页收藏面板含本地 + 网络两套列表，内容较多，居中卡片高度自适应、超出屏高则内滚。
    final reduceMotion = kcReduceMotion(App.rootContext);
    showGeneralDialog(
      context: App.rootContext,
      barrierDismissible: true,
      barrierLabel: 'Favorite'.tl,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, __) => _FavoriteDialog(
        panel: _FavoritePanel(
          cid: comic.id,
          type: comic.comicType,
          isFavorite: isFavorite,
          onFavorite: (local, network) {
            if (network != null) {
              isFavorite = network;
            }
            if (local != null) {
              isAddToLocalFav = local;
            }
            update();
          },
          favoriteItem: _toFavoriteItem(),
          updateTime: comic.findUpdateTime(),
        ),
      ),
      transitionBuilder: (context, animation, _, child) {
        if (reduceMotion) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.93, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  void quickFavorite() {
    var folder = appdata.settings['quickFavorite'];
    if (folder is! String) {
      return;
    }
    LocalFavoritesManager().addComic(
      folder,
      _toFavoriteItem(),
      null,
      comic.findUpdateTime(),
    );
    isAddToLocalFav = true;
    update();
    App.rootContext.showMessage(message: "Added".tl);
  }

  void share() async {
    final ctx = App.mainNavigatorKey?.currentContext ?? App.rootContext;
    final shareTags = <String>[];
    for (final entry in comic.tags.entries) {
      final key = entry.key.toLowerCase();
      if (key.contains('author') ||
          key.contains('artist') ||
          key.contains('作者') ||
          key.contains('更新') ||
          key.contains('time') ||
          key.contains('date')) {
        continue;
      }
      for (final tag in entry.value) {
        final trimmed = tag.trim();
        if (trimmed.isNotEmpty && !shareTags.contains(trimmed)) {
          shareTags.add(trimmed);
          if (shareTags.length >= 4) break;
        }
      }
      if (shareTags.length >= 4) break;
    }
    String? progressLabel;
    if (history != null && history!.ep > 0) {
      progressLabel = history!.page > 0
          ? 'EP.${history!.ep} · P.${history!.page}'
          : 'EP.${history!.ep}';
    }
    showKcShareSheet(
      ctx,
      title: comic.title,
      comicId: comic.id,
      author: comic.findAuthor(),
      sourceName: comicSource?.name,
      tags: shareTags,
      description: comic.description,
      url: comic.url,
      progressLabel: progressLabel,
      coverProvider: CachedImageProvider(
        comic.cover,
        sourceKey: comic.sourceKey,
        cid: comic.id,
      ),
    );
  }

  /// read the comic
  ///
  /// [ep] the episode number, start from 1
  ///
  /// [page] the page number, start from 1
  ///
  /// [group] the chapter group number, start from 1
  ///
  /// [forCoverSelection] when true, shows a "Set as Cover" action in the reader
  /// top bar so the user can pick a page as the comic cover.
  void read([int? ep, int? page, int? group, bool forCoverSelection = false]) {
    final context = App.mainNavigatorKey?.currentContext;
    if (context == null) return;
    context
        .to(
          () => Reader(
            type: comic.comicType,
            cid: comic.id,
            name: comic.title,
            chapters: comic.chapters,
            initialChapter: ep,
            initialPage: page,
            initialChapterGroup: group,
            history: history ?? History.fromModel(model: comic, ep: 0, page: 0),
            author: comic.findAuthor() ?? '',
            tags: comic.plainTags,
            forCoverSelection: forCoverSelection,
          ),
        )
        .then((_) {
          onReadEnd();
        });
  }

  void continueRead() {
    var ep = history?.ep ?? 1;
    var page = history?.page ?? 1;
    var group = history?.group;
    // 确保集数在有效范围内
    if (ep < 1) ep = 1;
    if (page < 1) page = 1;
    if (comic.chapters != null) {
      if (ep > comic.chapters!.length) ep = comic.chapters!.length;
      if (group != null && (group < 1 || group > comic.chapters!.groupCount)) {
        group = null;
      }
    }
    read(ep, page, group);
  }

  void onReadEnd();

  void download() async {
    final source = _requireSource();
    if (source == null) return;
    final archiveDownloader = source.archiveDownloader;
    if (LocalManager().isDownloading(comic.id, comic.comicType)) {
      App.rootContext.showMessage(message: "The comic is downloading".tl);
      return;
    }
    if (comic.chapters == null &&
        LocalManager().isDownloaded(comic.id, comic.comicType, 0)) {
      App.rootContext.showMessage(message: "The comic is downloaded".tl);
      return;
    }

    if (archiveDownloader != null) {
      bool useNormalDownload = false;
      List<ArchiveInfo>? archives;
      int selected = -1;
      bool isLoading = false;
      bool isGettingLink = false;
      await showDialog(
        context: App.rootContext,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setState) {
              return ContentDialog(
                title: "Download".tl,
                content: RadioGroup<int>(
                  groupValue: selected,
                  onChanged: (v) {
                    setState(() {
                      selected = v ?? selected;
                    });
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RadioListTile<int>(value: -1, title: Text("Normal".tl)),
                      ExpansionTile(
                        title: Text("Archive".tl),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        collapsedShape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        onExpansionChanged: (b) {
                          if (!isLoading && b && archives == null) {
                            isLoading = true;
                            archiveDownloader
                                .getArchives(comic.id)
                                .then((value) {
                                  if (value.success) {
                                    archives = value.data;
                                  } else {
                                    App.rootContext.showMessage(
                                      message: friendlySourceError(
                                        value.errorMessage,
                                      ),
                                    );
                                  }
                                  if (context.mounted) {
                                    setState(() {
                                      isLoading = false;
                                    });
                                  }
                                });
                          }
                        },
                        children: [
                          if (archives == null)
                            const ListLoadingIndicator().toCenter()
                          else
                            for (int i = 0; i < archives!.length; i++)
                              RadioListTile<int>(
                                value: i,
                                title: Text(archives![i].title),
                                subtitle: Text(archives![i].description),
                              ),
                        ],
                      ),
                    ],
                  ),
                ),
                actions: [
                  Button.filled(
                    isLoading: isGettingLink,
                    onPressed: () async {
                      if (selected == -1) {
                        useNormalDownload = true;
                        context.pop();
                        return;
                      }
                      setState(() {
                        isGettingLink = true;
                      });
                      var res = await archiveDownloader
                          .getDownloadUrl(comic.id, archives![selected].id);
                      if (!context.mounted) return;
                      if (res.error) {
                        App.rootContext.showMessage(
                          message: friendlySourceError(res.errorMessage),
                        );
                        setState(() {
                          isGettingLink = false;
                        });
                      } else if (context.mounted) {
                        if (res.data.isNotEmpty) {
                          LocalManager().addTask(
                            ArchiveDownloadTask(res.data, comic),
                          );
                          App.rootContext.showMessage(
                            message: "Download started".tl,
                          );
                        }
                        context.pop();
                      }
                    },
                    child: Text("Confirm".tl),
                  ),
                ],
              );
            },
          );
        },
      );
      if (!useNormalDownload) {
        return;
      }
    }

    if (comic.chapters == null) {
      LocalManager().addTask(
        ImagesDownloadTask(
          source: source,
          comicId: comic.id,
          comic: comic,
        ),
      );
    } else {
      List<int>? selected;
      var downloaded = <int>[];
      var localComic = LocalManager().find(comic.id, comic.comicType);
      if (localComic != null) {
        for (int i = 0; i < comic.chapters!.length; i++) {
          if (localComic.downloadedChapters.contains(
            comic.chapters!.ids.elementAt(i),
          )) {
            downloaded.add(i);
          }
        }
      }
      await showCenteredPanel(
        App.rootContext,
        _SelectDownloadChapter(
          comic.chapters!.titles.toList(),
          (v) => selected = v,
          downloaded,
        ),
      );
      if (selected == null) return;
      // 空选不能建任务：按钮改成「永远可点」之后，「全选下载」在整本已下完时
      // 会回一个空列表，直接 addTask 会留下一个 0 章节的僵尸任务（列表里一条
      // 永远 0% 的记录，还没法下）。这里挡掉并给一句明确的结果文案。
      if (selected!.isEmpty) {
        App.rootContext.showMessage(message: "The comic is downloaded".tl);
        return;
      }
      LocalManager().addTask(
        ImagesDownloadTask(
          source: source,
          comicId: comic.id,
          comic: comic,
          chapters: selected!.map((i) {
            return comic.chapters!.ids.elementAt(i);
          }).toList(),
        ),
      );
    }
    App.rootContext.showMessage(message: "Download started".tl);
    update();
  }

  void onTapTag(String tag, String namespace) {
    var target = comicSource?.handleClickTagEvent?.call(namespace, tag);
    var context = App.mainNavigatorKey?.currentContext;
    if (context == null) return;
    target?.jump(context);
  }

  void showMoreActions() {
    var context = App.rootContext;
    showMenuX(context, Offset(context.width - 16, context.padding.top), [
      // 下载
      if (comic.chapters != null)
        MenuEntry(
          icon: KcIcon(Symbols.download_rounded, size: 18),
          text: "Download".tl,
          onClick: download,
        ),
      // 评论
      if (comicSource?.commentsLoader != null)
        MenuEntry(
          icon: KcIcon(Symbols.chat_bubble_rounded, size: 18),
          text: (comic.commentCount ?? 'Comments'.tl).toString(),
          onClick: showComments,
        ),
      // 浏览器打开
      if (comic.url != null)
        MenuEntry(
          icon: KcIcon(Symbols.web_rounded, size: 18),
          text: "Open in Browser".tl,
          onClick: () => launchUrlString(comic.url!),
        ),
      // 评分
      if (comicSource?.isLogged == true &&
          comicSource?.starRatingFunc != null)
        MenuEntry(
          icon: KcIcon(Symbols.star_rounded, size: 18),
          text: "Rating".tl,
          onClick: starRating,
        ),
      // 复制 URL
      if (comic.url != null)
        MenuEntry(
          icon: KcIcon(Symbols.link_rounded, size: 18),
          text: "Copy URL".tl,
          onClick: () {
            Clipboard.setData(ClipboardData(text: comic.url!));
            context.showMessage(message: "Copied".tl);
          },
        ),
      // 恢复默认封面
      if (CustomCoverManager.hasCustomCover(comic.sourceKey, comic.id))
        MenuEntry(
          icon: KcIcon(Symbols.refresh_rounded, size: 18),
          text: "Restore Default Cover".tl,
          onClick: () => _restoreCover(context),
        ),
      // Debug
      if (appdata.settings['debug'] == true)
        MenuEntry(
          icon: KcIcon(Symbols.info_rounded, size: 18),
          text: "Debug Info".tl,
          onClick: () {
            context.showMessage(message: comicSource?.key ?? comic.sourceKey);
          },
        ),
    ]);
  }

  Future<void> _changeCover(BuildContext context) async {
    final file = await selectFile(
      ext: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'],
    );
    if (file == null) return;

    final success = await CustomCoverManager.setCustomCover(
      comic.sourceKey,
      comic.id,
      file.path,
    );
    if (success) {
      if (context.mounted) {
        context.showMessage(message: "Cover changed".tl);
      }
      update();
    }
  }

  Future<void> _restoreCover(BuildContext context) async {
    await CustomCoverManager.removeCustomCover(comic.sourceKey, comic.id);
    if (context.mounted) {
      context.showMessage(message: "Cover restored".tl);
    }
    update();
  }

  void showComments() {
    final source = _requireSource();
    if (source == null) return;
    showSideBar(
      App.rootContext,
      CommentsPage(data: comic, source: source),
    );
  }

  void starRating() {
    final source = _requireSource();
    final starRatingFunc = source?.starRatingFunc;
    if (source == null || !source.isLogged || starRatingFunc == null) {
      return;
    }
    var rating = 0.0;
    var isLoading = false;
    showDialog(
      context: App.rootContext,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => ContentDialog(
          title: "Rating".tl,
          contentPadding: ContentDialog.hPadding,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 100,
                child: Center(
                  child: SizedBox(
                    width: 210,
                    child: Column(
                      children: [
                        const SizedBox(height: 10),
                        RatingWidget(
                          padding: 2,
                          onRatingUpdate: (value) => rating = value,
                          value: 1,
                          selectable: true,
                          size: 40,
                        ),
                        const Spacer(),
                        Button.filled(
                          isLoading: isLoading,
                          onPressed: () {
                            setState(() {
                              isLoading = true;
                            });
                            starRatingFunc(
                              comic.id,
                              rating.round(),
                            ).then((value) {
                              if (value.success) {
                                App.rootContext.showMessage(
                                  message: "Success".tl,
                                );
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                              } else {
                                App.rootContext.showMessage(
                                  message: friendlySourceError(
                                    value.errorMessage,
                                  ),
                                );
                                if (dialogContext.mounted) {
                                  setState(() {
                                    isLoading = false;
                                  });
                                }
                              }
                            });
                          },
                          child: Text("Submit".tl),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
