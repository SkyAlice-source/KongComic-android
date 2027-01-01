import 'dart:async';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:shimmer_animation/shimmer_animation.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/components/scroll_top_fab.dart';
import 'package:kong_comic/components/rich_comment_content.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/consts.dart';
import 'package:kong_comic/foundation/custom_cover.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/image_provider/cached_image.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/res.dart';
import 'package:kong_comic/network/download.dart';
import 'package:kong_comic/network/cache.dart';
import 'package:kong_comic/pages/downloading_page.dart';
import 'package:kong_comic/pages/favorites/favorites_page.dart';
import 'package:kong_comic/pages/migrate_comic_page.dart';
import 'package:kong_comic/pages/reader/reader.dart';
import 'package:kong_comic/utils/file_type.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/tags_translation.dart';
import 'package:kong_comic/utils/translations.dart';
import 'dart:math' as math;

part 'comments_page.dart';

part 'chapters.dart';

part 'thumbnails.dart';

part 'favorite.dart';

part 'comments_preview.dart';

part 'actions.dart';

part 'cover_viewer.dart';

class ComicPage extends StatefulWidget {
  const ComicPage({
    super.key,
    required this.id,
    required this.sourceKey,
    this.cover,
    this.title,
    this.heroID,
    this.heroTag,
  });

  final String id;

  final String sourceKey;

  final String? cover;

  final String? title;

  final int? heroID;

  /// 不走列表 [heroID] 计数时，调用方直接给一个稳定的封面 Hero 标签
  /// （如首页轮播按漫画 id 拼的 `coverHome_<id>`），详情页与占位封面对齐。
  final String? heroTag;

  @override
  State<ComicPage> createState() => _ComicPageState();
}

class _ComicPageState extends LoadingState<ComicPage, ComicDetails>
    with _ComicPageActions, AutoListenMixin {
  @override
  History? history;

  bool showAppbarTitle = false;

  var scrollController = ScrollController();

  bool isDownloaded = false;

  DownloadTask? _downloadTask;
  AutoListenHandle? _downloadTaskHandle;

  void _findDownloadTask() {
    var target = LocalManager().downloadingTasks
        .cast<DownloadTask?>()
        .firstWhere(
          (t) =>
              t != null &&
              t.id == widget.id &&
              t.comicType == ComicType.fromKey(widget.sourceKey),
          orElse: () => null,
        );
    // DownloadTask 重写了 ==（按 id/comicType），取消后重新添加同一漫画会生成
    // 新实例但值相等，必须按 identical 判断，避免继续监听已移出队列的旧实例。
    if (!identical(target, _downloadTask)) {
      _downloadTaskHandle?.cancel();
      _downloadTaskHandle = null;
      _downloadTask = target;
      if (target != null) {
        _downloadTaskHandle = listen(target, _onDownloadProgress);
      }
    }
  }

  void _onDownloadProgress() {
    _findDownloadTask();
    if (mounted) setState(() {});
  }

  bool showFAB = false;

  String get _coverHeroTag => widget.heroTag ?? "cover${widget.heroID}";

  /// 详情页描述折叠状态：超过 4 行时折叠，点击在展开/收起间切换。
  bool _descExpanded = false;

  /// 收藏状态：由 [loadData] 阶段提前查 folder 得到的最终值，
  /// 避免进入页面后异步 setState 导致收藏图标先「未收藏」再跳「已收藏」的闪烁。
  bool? _serverFavorited;

  @override
  void onReadEnd() {
    history ??= HistoryManager().find(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    update();
  }

  @override
  Widget buildLoading() {
    return _ComicPageLoadingPlaceHolder(
      cover: widget.cover,
      title: widget.title,
      sourceKey: widget.sourceKey,
      cid: widget.id,
      heroID: widget.heroID,
      heroTag: widget.heroTag,
    );
  }

  @override
  Widget buildError() {
    final isDownloaded = LocalManager().isDownloaded(
      widget.id,
      ComicType.fromKey(widget.sourceKey),
    );
    Widget? action;
    if (isDownloaded) {
      action = Button.filled(
        child: Text("Read".tl),
        onPressed: () {
          final localComic = LocalManager().find(
            widget.id,
            ComicType.fromKey(widget.sourceKey),
          );
          if (localComic == null) {
            context.showMessage(message: "Local comic not found".tl);
            return;
          }
          localComic.read();
        },
      );
    }
    return NetworkError(
      message: error!,
      retry: retry,
      action: action,
      // 详情页是从列表 / 首页 / 历史带着封面与标题进来的。加载失败时顶栏必须
      // 留住作品名，否则整页只剩一颗返回箭头，看起来像跳错了页面、也失去了
      // 「失败的是哪一部」的上下文。历史记录兜底：从搜索结果、收藏、深链等
      // 不带 title 的入口进来时，本地历史里通常已经有这个名字。
      title: widget.title ?? history?.title ?? "Details".tl,
    );
  }

  @override
  void initState() {
    listen(scrollController, onScroll);
    listen(LocalManager(), _onDownloadProgress);
    super.initState();
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  @override
  void update() {
    setState(() {});
  }

  @override
  ComicDetails get comic => data!;

  void onScroll() {
    var offset =
        scrollController.position.pixels -
        scrollController.position.minScrollExtent;
    var showFAB = offset > 0;
    if (showFAB != this.showFAB) {
      setState(() {
        this.showFAB = showFAB;
      });
    }
    if (offset > 100) {
      if (!showAppbarTitle) {
        setState(() {
          showAppbarTitle = true;
        });
      }
    } else {
      if (showAppbarTitle) {
        setState(() {
          showAppbarTitle = false;
        });
      }
    }
  }

  var isFirst = true;

  @override
  Widget buildContent(BuildContext context, ComicDetails data) {
    final hasReadHistory =
        history != null && (history!.ep > 1 || history!.page > 1);
    return Scaffold(
      // 长章节列表滚下去之后，页面上部那颗「Read / Continue」早就看不见了，
      // 原来只剩一颗回顶 FAB，单手无法直接开始阅读。滚动后补一颗常驻的
      // 扩展 CTA，与回顶竖排放在右下拇指区；两者各有独立 heroTag。
      floatingActionButton: showFAB
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ScrollTopFab(
                  heroTag: 'comicScrollTopFab',
                  onPressed: () {
                    scrollController.animateTo(
                      0,
                      duration: AppAnimations.duration(
                        const Duration(milliseconds: 400),
                      ),
                      // 弹簧曲线在回顶这种长距离滚动上会顿一下；改匀速收尾。
                      curve: Curves.easeOutCubic,
                    );
                  },
                ),
                const SizedBox(height: kcSpaceSm),
                FloatingActionButton.extended(
                  heroTag: 'comicReadFab',
                  shape: StadiumBorder(
                    side: kcIsAmoled()
                        ? BorderSide(
                            color: Theme.of(context).colorScheme.outlineVariant,
                            width: kcHairline,
                          )
                        : BorderSide.none,
                  ),
                  elevation: 0,
                  highlightElevation: 0,
                  focusElevation: 0,
                  hoverElevation: 0,
                  disabledElevation: 0,
                  // 与页顶主 CTA 同一套配色：品牌红底白字，AMOLED 走中性深灰。
                  backgroundColor: kcIsAmoled()
                      ? Theme.of(context).colorScheme.surfaceContainerHighest
                      : kcAccentColor(context),
                  foregroundColor: kcOnAccent(context),
                  onPressed: hasReadHistory ? continueRead : () => read(),
                  icon: KcIcon(
                    Symbols.play_arrow_rounded,
                    size: 20,
                    filled: true,
                    color: kcOnAccent(context),
                  ),
                  label: Text(
                    (hasReadHistory ? 'Continue' : 'Read').tl,
                    style: const TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: SmoothCustomScrollView(
          controller: scrollController,
          slivers: [
            ...buildTitle(),
            buildActions(),
            buildDescription(),
            buildInfo(),
            buildChapters(),
            buildComments(),
            buildThumbnails(),
            buildRecommend(),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: context.padding.bottom + 80,
              ), // Add additional padding for FAB
            ),
          ],
        ),
      ),
    );
  }

  /// 下拉刷新：重新拉取详情数据并校正收藏/历史状态。
  /// 本地漫画详情页不会停留（[loadData] 会跳转阅读器），无需刷新，直接返回。
  Future<void> _refresh() async {
    if (widget.sourceKey == 'local') return;
    Res<ComicDetails> res;
    // 源脚本/网络层可能直接抛异常而不是返回 Res.error（首载路径已由
    // loadDataWithRetry 兜住），下拉刷新这里也要兜，否则刷新失败静默无提示。
    try {
      res = await loadData();
    } catch (e) {
      if (!mounted) return;
      context.showMessage(message: friendlyError(e));
      return;
    }
    if (!mounted) return;
    if (res.success) {
      data = res.data;
      await onDataLoaded();
      // onDataLoaded 内部可能再 await（二次 gap），这里要重新检查。
      if (!mounted) return;
      setState(() {});
    } else {
      context.showMessage(
        message: friendlyError(res.errorMessage ?? "Refresh Failed".tl),
      );
    }
  }

  @override
  Future<Res<ComicDetails>> loadData() async {
    if (widget.sourceKey == 'local') {
      var localComic = LocalManager().find(widget.id, ComicType.local);
      if (localComic == null) {
        return Res.error('Local comic not found'.tl);
      }
      var history = HistoryManager().find(widget.id, ComicType.local);
      if (isFirst) {
        Future.microtask(() {
          App.mainNavigatorKey?.currentContext?.toReplacement(() {
            return Reader(
              type: ComicType.local,
              cid: widget.id,
              name: localComic.title,
              chapters: localComic.chapters,
              initialPage: history?.page,
              initialChapter: history?.ep,
              initialChapterGroup: history?.group,
              history:
                  history ??
                  History.fromModel(model: localComic, ep: 0, page: 0),
              author: localComic.subTitle ?? '',
              tags: localComic.tags,
            );
          });
        });
        isFirst = false;
      }
      await Future.delayed(const Duration(milliseconds: 200));
      // 内部标记：本地漫画已在上面跳转 Reader 并 pop 详情页，
      // 返回 error 仅用于结束加载流程（不展示给用户）。
      return const Res.error('Local comic');
    }
    var comicSource = ComicSource.find(widget.sourceKey);
    if (comicSource == null) {
      return Res.error('Comic source not found'.tl);
    }
    isAddToLocalFav = LocalFavoritesManager().isExist(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    history = HistoryManager().find(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    // 提前查 folder 收藏，得到最终 isFavorite，避免进入页面后异步 setState 闪烁。
    _serverFavorited = null;
    if (comicSource.favoriteData?.loadFolders != null && comicSource.isLogged) {
      try {
        final res = await comicSource.favoriteData!.loadFolders!(widget.id);
        if (!res.error && res.subData is List) {
          _serverFavorited = (List<String>.from(res.subData)).isNotEmpty;
        }
      } catch (_) {
        // 查询失败时回退到源的 isFavorite。
      }
    }
    return comicSource.loadComicInfo!(widget.id);
  }

  @override
  Future<void> onDataLoaded() async {
    isLiked = comic.isLiked ?? false;
    // folder 查询已在 [loadData] 阶段提前完成（写入 [_serverFavorited]），
    // 此处直接使用最终值，避免先显示「未收藏」再跳「已收藏」的闪烁。
    isFavorite = _serverFavorited ?? comic.isFavorite ?? false;
    if (comic.chapters == null) {
      isDownloaded = LocalManager().isDownloaded(comic.id, comic.comicType, 0);
    }
  }

  Iterable<Widget> buildTitle() sync* {
    final desc = (comic.description ?? '').trim();
    yield SliverAppbar(
      title: AnimatedOpacity(
        opacity: showAppbarTitle ? 1.0 : 0.0,
        duration: AppAnimations.duration(const Duration(milliseconds: 200)),
        child: Text(comic.title),
      ),
    );

    yield SliverLazyToBoxAdapter(
      child: Stack(
        children: [
          if (!kcIsAmoled())
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Opacity(
                          opacity:
                              Theme.of(context).brightness == Brightness.dark
                              ? 0.34
                              : 0.22,
                          // 顶边淡入：定宽顶栏（pinned SliverAppbar）画的是不透明
                          // 页面底色，而这块封面模糊从自己的顶边以 85% 强度起步，
                          // 两者之间就是一条硬色带（用户看到的「分层」）。用
                          // dstIn 渐变把模糊图的顶部 alpha 收到 0，接缝处与顶栏
                          // 底色完全同色，滚动时才逐渐显影。
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.white],
                              stops: [0.0, 0.4],
                            ).createShader(rect),
                            child: ImageFiltered(
                              imageFilter: ImageFilter.blur(
                                sigmaX: 28,
                                sigmaY: 28,
                              ),
                              child: Image(
                                image: CachedImageProvider(
                                  widget.cover ?? comic.cover,
                                  sourceKey: comic.sourceKey,
                                  cid: comic.id,
                                ),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Theme.of(context).scaffoldBackgroundColor
                                    .withValues(alpha: 0.15),
                                Theme.of(context).scaffoldBackgroundColor,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: kcSpaceSm, bottom: kcSpaceXs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(width: 16),
                GestureDetector(
                  onTap: () => _viewCover(context),
                  onLongPress: () => _saveCover(context),
                  child: Hero(
                    tag: _coverHeroTag,
                    child: Container(
                      decoration: BoxDecoration(
                        color: context.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(kcCardRadius),
                        boxShadow: [
                          BoxShadow(
                            color: context.colorScheme.outlineVariant,
                            blurRadius: 1,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      height: 144,
                      width: 144 * 0.72,
                      clipBehavior: Clip.antiAlias,
                      child: CoverBox(
                        // 以前这里是裸 AnimatedImage：加载中是一片空底色，慢网下
                        // 唯一的信息是「这块位置将来会有图」；失败则什么也看不到，
                        // 详情页连重试入口都没有。改走统一封面链后，占位是书名
                        // 首字、慢加载有百分比环、失败可点重试。
                        image: CachedImageProvider(
                          widget.cover ?? comic.cover,
                          sourceKey: comic.sourceKey,
                          cid: comic.id,
                        ),
                        label: comic.title,
                        initialFontSize: 40,
                        showProgressPercent: true,
                        // 封面只有 104dp 宽，放不下「⟳ 重试」那条 pill，用紧凑圆点。
                        retryable: false,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        comic.title,
                        style: TextStyle(
                          fontSize: kcSectionTitle,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      if (comic.subTitle != null)
                        SelectableText(
                          comic.subTitle!,
                          style: TextStyle(
                            fontSize: kcBody,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ).paddingVertical(4),
                      Text(
                        (ComicSource.find(comic.sourceKey)?.name) ?? '',
                        style: TextStyle(
                          fontSize: kcCaption,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      _buildHeaderMeta(context),
                      // 封面右下原本整片空白：短书名时右列只有三四行，不到封面一半高。
                      // 补两行简介预览（完整简介仍在下方 Description 卡），把头部密度
                      // 拉齐到封面高度，不再像「信息只写了一半」。
                      if (desc.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: kcSpace6),
                          child: Text(
                            desc,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcCaption,
                              height: 1.4,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 详情页头部唯一展示「最近更新」的位置。以前这一行同时塞了评分（信息卡
  /// 里的 StarRating 已展示同一数据）和更新时间（信息卡又写一遍「更新时间」），
  /// 同一屏出现两份；现在只留更新时间，信息卡里的重复行改由本值是否存在决定
  /// 是否兜底显示。
  String? get _headerUpdatedTime => comic.findUpdateTime();

  Widget _buildHeaderMeta(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final upd = _headerUpdatedTime;
    if (upd == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: kcSpaceSm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KcIcon(Symbols.update_rounded, size: 14, color: cs.onSurfaceVariant),
          const SizedBox(width: kcSpaceXs),
          Flexible(
            child: Text(
              "Updated @time".tlParams({'time': upd}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: kcCaption, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildActions() {
    bool isWideRow = context.width >= changePoint2;
    bool hasHistory = history != null && (history!.ep > 1 || history!.page > 1);
    final secondaryActions = <Widget>[
      _ActionButton(
        icon: const KcIcon(Symbols.download_rounded, size: 21),
        activeIcon: KcIcon(
          Symbols.check_circle_rounded,
          size: 21,
          color: kcBrandAdaptive(context),
        ),
        isActive: isDownloaded,
        text: isDownloaded ? "Downloaded".tl : 'Download'.tl,
        onPressed: download,
        isLoading: _downloadTask != null,
        vertical: true,
      ),
      if (data!.isLiked != null)
        _ActionButton(
          icon: const KcIcon(Symbols.thumb_up_rounded, size: 21),
          activeIcon: KcIcon(
            Symbols.thumb_up_rounded,
            size: 21,
            color: kcBrandAdaptive(context),
            filled: true,
          ),
          isActive: isLiked,
          text:
              ((data!.likesCount != null)
                      ? (data!.likesCount! + (isLiked ? 1 : 0))
                      : (isLiked ? 'Liked'.tl : 'Like'.tl))
                  .toString(),
          isLoading: isLiking,
          onPressed: likeOrUnlike,
          vertical: true,
        ),
      _ActionButton(
        icon: KcHeartBounce(
          active: isFavorite || isAddToLocalFav,
          child: const KcIcon(Symbols.favorite_rounded, size: 21),
        ),
        activeIcon: KcHeartBounce(
          active: isFavorite || isAddToLocalFav,
          child: KcIcon(
            Symbols.favorite_rounded,
            size: 21,
            color: kcBrandAdaptive(context),
            filled: true,
            animateFill: true,
          ),
        ),
        isActive: isFavorite || isAddToLocalFav,
        text: (isFavorite || isAddToLocalFav) ? 'Favorited'.tl : 'Favorite'.tl,
        onPressed: openFavPanel,
        onLongPressed: quickFavorite,
        vertical: true,
      ),
      if (comicSource?.commentsLoader != null)
        _ActionButton(
          icon: const KcIcon(Symbols.chat_bubble_rounded, size: 21),
          text: (comic.commentCount ?? 'Comments'.tl).toString(),
          onPressed: showComments,
          vertical: true,
        ),
      _ActionButton(
        icon: const KcIcon(Symbols.share_rounded, size: 21),
        text: 'Share'.tl,
        onPressed: share,
        vertical: true,
      ),
      if (comicSource != null)
        _ActionButton(
          icon: const KcIcon(Symbols.swap_horiz_rounded, size: 21),
          text: 'Migrate'.tl,
          onPressed: () {
            context.to(
              () => MigrateComicPage(
                sourceKey: comic.sourceKey,
                comicId: comic.id,
                title: comic.title,
                comicType: comic.comicType,
              ),
            );
          },
          vertical: true,
        ),
      Builder(
        builder: (btnCtx) => _ActionButton(
          // 「换封面」是普通动作，不是选中态：以前给了红色 activeIcon + isActive，
          // 看起来像跟「已收藏」一样的开关，语义色被滥用。只保留是否已自定义
          // 封面的副标题提示，图标与其它动作同为中性。
          icon: const KcIcon(Symbols.image_rounded, size: 21),
          text: "Cover".tl,
          onPressed: () => _showCoverMenu(btnCtx),
          vertical: true,
        ),
      ),
    ];

    String? rightMeta;
    if (hasHistory && history!.maxPage != null) {
      rightMeta =
          '${_lastReadEp().name} · P${history!.page}/${history!.maxPage}';
    } else if (hasHistory) {
      rightMeta = _lastReadEp().name;
    } else if (_chapterTotal != null) {
      rightMeta = '$_chapterTotal ${"Chapters".tl}';
    }

    // 主 CTA 走全站唯一的 KcPrimaryCta（品牌红胶囊），右侧附注作为 trailing。
    // 已读到最后一页时不说「继续」，改成「已读完」+ 重读图标。
    final finished =
        history != null &&
        (history!.maxPage ?? 0) > 0 &&
        history!.page >= (history!.maxPage ?? 0);
    final primaryReadPill = KcPrimaryCta(
      expand: true,
      label: finished
          ? "Completed".tl
          : (hasHistory ? "Continue".tl : "Read".tl),
      icon: finished ? Symbols.replay_rounded : Symbols.play_arrow_rounded,
      onTap: hasHistory ? continueRead : read,
      trailing: rightMeta == null
          ? null
          : Text(
              rightMeta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: kcCaption,
                fontWeight: FontWeight.w500,
                color: kcOnAccent(context).withValues(alpha: 0.92),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
    );

    return SliverLazyToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 手机与窄平板统一上下两行（避免 600–840dp 下 340dp 主胶囊把 6 个
          // 图标挤成截断）；840dp+ 宽屏平板主胶囊与图标组并排，一屏更紧凑。
          if (!isWideRow) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                0,
                kcSpaceLg,
                kcSpaceSm,
              ),
              child: primaryReadPill,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
              child: Row(
                children: secondaryActions
                    .map((action) => Expanded(child: action))
                    .toList(),
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                kcSpaceXs,
                kcSpaceLg,
                kcSpaceSm,
              ),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: primaryReadPill,
                  ),
                  const SizedBox(width: kcSpaceLg),
                  Expanded(
                    child: Row(
                      children: secondaryActions
                          .map((action) => Expanded(child: action))
                          .toList(),
                    ),
                  ),
                ],
              ),
            ),
          if (_downloadTask != null)
            _DownloadStatusCard(
              task: _downloadTask!,
              // 卡片本身不再承载取消等破坏性动作（误触会删掉已下好的文件），
              // 点卡片进下载队列页，取消/置顶等动作在那里完成。
              onOpenQueue: () =>
                  showPopUpWidget(context, const DownloadingPage()),
            ).paddingHorizontal(16).paddingTop(8).paddingBottom(4),
          const SizedBox(height: kcSpaceSm),
        ],
      ).paddingTop(kcSpaceMd),
    );
  }

  /// 章节总数。章节表缺失（本地散图 / 源未返回）时返回 null，主按钮右侧
  /// 就整段不画 —— 否则会剩一条孤零零的竖线加一个「0 章节」。
  int? get _chapterTotal {
    final c = comic.chapters;
    if (c == null || c.length == 0) return null;
    return c.length;
  }

  /// 「上次阅读」的章节文案。章节表缺失或索引越界时退回纯「上次阅读」。
  ///
  /// 拆成 prefix + name 两段返回：进度注脚可以把前缀渲染成小灰字、章节名渲染成
  /// 加粗深色字，避免整行同字重导致前缀比章名还抢眼。
  ({String? prefix, String name}) _lastReadEp() {
    final h = history;
    final chapters = comic.chapters;
    final fallback = (prefix: null, name: 'Last Reading'.tl);
    if (h == null) return fallback;
    if (chapters == null) return fallback;
    var epName = 'E${h.ep}';
    String? groupName;
    try {
      if (h.group == null) {
        epName = chapters.titles.elementAt(
          math.min(h.ep - 1, chapters.length - 1),
        );
      } else {
        groupName = chapters.groups.elementAt(h.group! - 1);
        epName = chapters
            .getGroupByIndex(h.group! - 1)
            .values
            .elementAt(h.ep - 1);
      }
    } catch (_) {
      // 章节信息解析失败时保留兜底文案（E<n>），不影响进度展示。
    }
    if (groupName != null) {
      return (prefix: 'Last Reading'.tl, name: '$groupName $epName');
    }
    return (prefix: 'Last Reading'.tl, name: epName);
  }

  Widget buildDescription() {
    if (comic.description == null || comic.description!.trim().isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    final desc = comic.description!;
    // 估算行数：超过 4 行时才提供折叠，避免短描述也显示「展开」按钮。
    final baseStyle = DefaultTextStyle.of(
      context,
    ).style.merge(const TextStyle(height: 1.5));
    final painter = TextPainter(
      text: TextSpan(text: desc, style: baseStyle),
      textDirection: TextDirection.ltr,
      maxLines: 4,
    )..layout(maxWidth: context.width - 32);
    final needFold = painter.didExceedMaxLines;
    painter.dispose();

    final cs = Theme.of(context).colorScheme;
    return SliverLazyToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceMd,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius22),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Material(
            color: kcTonalCard(context),
            borderRadius: BorderRadius.circular(kcRadius22),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(kcSpaceLg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Description".tl,
                    style: TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: kcSpaceSm),
                  AnimatedSize(
                    duration: kcReduceMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: SelectableText(
                      desc,
                      style: TextStyle(
                        fontSize: kcBody,
                        height: 1.55,
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: _descExpanded || !needFold ? null : 4,
                    ).fixWidth(double.infinity),
                  ),
                  if (needFold)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Button.text(
                        onPressed: () =>
                            setState(() => _descExpanded = !_descExpanded),
                        child: Text(
                          _descExpanded ? "Collapse".tl : "Show more".tl,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildInfo() {
    if (comic.tags.isEmpty &&
        comic.uploader == null &&
        comic.uploadTime == null &&
        comic.updateTime == null &&
        comic.maxPage == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }

    /// 可点按筛选的题材标签才用胶囊：浅灰底 + 发丝描边。
    Widget buildTag({required String text, VoidCallback? onTap}) {
      final cs = Theme.of(context).colorScheme;
      final bgColor = cs.surface;
      final textColor = cs.onSurface;
      final borderColor = kcTonalBorder(context);

      final borderRadius = BorderRadius.circular(kcRadius10);
      const padding = EdgeInsets.symmetric(horizontal: 10, vertical: 5);

      Widget textWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: textColor,
                fontSize: kcCaption,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ).padding(padding);

      if (onTap != null) {
        return Material(
          color: bgColor,
          borderRadius: borderRadius,
          child: InkWell(
            borderRadius: borderRadius,
            onTap: onTap,
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: text));
              context.showMessage(message: "Copied".tl);
            },
            onSecondaryTapDown: (details) {
              showMenuX(context, details.globalPosition, [
                MenuEntry(
                  icon: KcIcon(Symbols.visibility_rounded, size: 18),
                  text: "View".tl,
                  onClick: onTap,
                ),
                MenuEntry(
                  icon: KcIcon(Symbols.content_copy_rounded, size: 18),
                  text: "Copy".tl,
                  onClick: () {
                    Clipboard.setData(ClipboardData(text: text));
                    context.showMessage(message: "Copied".tl);
                  },
                ),
              ]);
            },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                border: Border.all(color: borderColor, width: 0.5),
              ),
              child: textWidget,
            ),
          ),
        );
      } else {
        return Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
            border: Border.all(color: borderColor, width: 0.5),
          ),
          child: textWidget,
        );
      }
    }

    /// 单值字段（作者 / 上传者 / 时间 / 页数）走纯文本，不套胶囊：
    /// 以前每个值都包一层浅灰圆角块，整张信息卡像一排可编辑控件，且跟真正
    /// 可点筛选题材的标签 chip 同形态，信息值与筛选控件分不清。纯文本保留
    /// 点按（跳作者）与长按复制。
    Widget buildPlainValue({
      required String text,
      IconData? icon,
      VoidCallback? onTap,
    }) {
      final cs = Theme.of(context).colorScheme;
      final content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            KcIcon(icon, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: kcSpaceXs),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: kcBody,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
        ],
      ).padding(const EdgeInsets.symmetric(vertical: kcSpaceXs));
      if (onTap == null) return content;
      return InkWell(
        borderRadius: BorderRadius.circular(kcRadius6),
        onTap: onTap,
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: text));
          context.showMessage(message: "Copied".tl);
        },
        child: content,
      );
    }

    String formatTime(String time) {
      var t = int.tryParse(time);
      if (t != null && t > 1000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(
          t,
        ).toString().substring(0, 19);
      }
      if (t != null) {
        return DateTime.fromMillisecondsSinceEpoch(
          t * 1000,
        ).toString().substring(0, 19);
      }
      if (time.contains('T') || time.contains('Z')) {
        // 源返回的字符串不一定是合法 ISO8601（如 "... UTC"、"... GMT"），
        // DateTime.parse 抛 FormatException 会让详情页 build 整页崩。
        var t = DateTime.tryParse(time);
        if (t != null) {
          return t.toString().substring(0, 19);
        }
      }
      return time;
    }

    /// 有些漫画源把站点上的「更新：2026-07-14」整段抓成了标签值本身
    /// （value 里带着开头的冒号，如 `": 2026-07-14"`、`"：2026-07-14"`）。
    /// 直接渲染就会在彩色 chip 里多出一个游离冒号，看起来像「冒号和日期
    /// 粘在一起」。这里只对显示文本剥掉开头的冒号（半角/全角）与空白，
    /// 点按事件仍用原值，避免影响源自己的 handleClickTagEvent 匹配。
    String stripTagPrefix(String v) {
      final cleaned = v.replaceFirst(RegExp(r'^\s*[:：]\s*'), '').trim();
      return cleaned.isEmpty ? v : cleaned;
    }

    // 两列对齐行：左侧固定宽度类目标签（如「作者」「标签」），右侧标签组自动换行
    // 且第二行与第一行标签左对齐，彻底把「类目」和「标签值」在视觉上区分开。
    Widget buildInfoRow({required String label, required List<Widget> chips}) {
      final cs = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.only(bottom: kcSpaceMd),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 58,
              child: Padding(
                padding: const EdgeInsets.only(top: kcSpace6, right: kcSpaceSm),
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Wrap(
                runSpacing: kcSpace6,
                spacing: kcSpace6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: chips,
              ),
            ),
          ],
        ),
      );
    }

    bool enableTranslation =
        App.locale.languageCode == 'zh' &&
        (comicSource?.enableTagsTranslate ?? false);

    bool isAuthorKey(String key) {
      final k = key.toLowerCase();
      return k.contains('author') ||
          k.contains('artist') ||
          key.contains('作者') ||
          key.contains('画师') ||
          key.contains('畫師');
    }

    String tagText(String tag, String key) => enableTranslation
        ? TagsTranslation.translationTagWithNamespace(
            stripTagPrefix(tag),
            key.toLowerCase(),
          )
        : stripTagPrefix(tag);

    final cs = Theme.of(context).colorScheme;
    return SliverLazyToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kcSpaceLg, 0, kcSpaceLg, kcSpaceMd),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius22),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Material(
            color: kcTonalCard(context),
            borderRadius: BorderRadius.circular(kcRadius22),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                kcSpaceLg,
                kcSpaceLg,
                kcSpaceSm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Information".tl,
                    style: TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: kcSpaceSm),
                  if (comic.stars != null)
                    Row(
                      children: [
                        StarRating(
                          value: comic.stars!,
                          size: 20,
                          onTap: starRating,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          comic.stars!.toStringAsFixed(2),
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ).paddingBottom(kcSpaceSm),
                  for (var e in comic.tags.entries)
                    if (e.value.isNotEmpty)
                      buildInfoRow(
                        label: e.key.ts(comicSource?.key ?? comic.sourceKey),
                        chips: [
                          for (var tag in e.value)
                            isAuthorKey(e.key)
                                ? buildPlainValue(
                                    text: tagText(tag, e.key),
                                    icon: Symbols.person_rounded,
                                    // 点按传原值：源可能按原字符串匹配跳转目标。
                                    onTap: () => onTapTag(tag, e.key),
                                  )
                                : buildTag(
                                    text: tagText(tag, e.key),
                                    onTap: () => onTapTag(tag, e.key),
                                  ),
                        ],
                      ),
                  if (comic.uploader != null)
                    buildInfoRow(
                      label: 'Uploader'.tl,
                      chips: [buildPlainValue(text: comic.uploader!)],
                    ),
                  if (comic.uploadTime != null)
                    buildInfoRow(
                      label: 'Upload Time'.tl,
                      chips: [
                        buildPlainValue(
                          text: stripTagPrefix(formatTime(comic.uploadTime!)),
                        ),
                      ],
                    ),
                  // 更新时间只在头部展示（见 _headerUpdatedTime）。仅当头部
                  // 取不到可读时间而原始字段存在时，才在这里兜底一行，避免
                  // 同一屏两份「更新 2026-12-15」。
                  if (comic.updateTime != null && _headerUpdatedTime == null)
                    buildInfoRow(
                      label: 'Update Time'.tl,
                      chips: [
                        buildPlainValue(
                          text: stripTagPrefix(formatTime(comic.updateTime!)),
                        ),
                      ],
                    ),
                  if (comic.maxPage != null)
                    buildInfoRow(
                      label: 'Pages'.tl,
                      chips: [buildPlainValue(text: comic.maxPage.toString())],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildChapters() {
    if (comic.chapters == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return _ComicChapters(
      history: history,
      groupedMode: comic.chapters!.isGrouped,
    );
  }

  Widget buildThumbnails() {
    if (comic.thumbnails == null && comicSource?.loadComicThumbnail == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return const _ComicThumbnails();
  }

  Widget buildRecommend() {
    if (comic.recommend == null || comic.recommend!.isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: KcSectionHeader(title: "Related".tl)),
        SliverGridComics(comics: comic.recommend!),
      ],
    );
  }

  Widget buildComments() {
    if (comic.comments == null || comic.comments!.isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return _CommentsPart(comments: comic.comments!, showMore: showComments);
  }

  void _showCoverMenu(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox?;
    final offset = renderBox?.localToGlobal(
      Offset(renderBox.size.width, renderBox.size.height),
    );
    showMenuX(
      context,
      offset ??
          Offset(context.width - 16, kToolbarHeight + context.padding.top),
      [
        MenuEntry(
          icon: KcIcon(Symbols.image_rounded, size: 18),
          text: "Local Image".tl,
          onClick: () => _changeCover(context),
        ),
        MenuEntry(
          icon: KcIcon(Symbols.book_2_rounded, size: 18),
          text: "From Comic Pages".tl,
          onClick: () {
            read(1, 1, null, true);
          },
        ),
        if (CustomCoverManager.hasCustomCover(comic.sourceKey, comic.id))
          MenuEntry(
            icon: KcIcon(Symbols.refresh_rounded, size: 18),
            text: "Restore Default Cover".tl,
            onClick: () => _restoreCover(context),
          ),
      ],
    );
  }

  void _viewCover(BuildContext context) {
    final imageProvider = CachedImageProvider(
      widget.cover ?? comic.cover,
      sourceKey: comic.sourceKey,
      cid: comic.id,
    );

    context.to(
      () => _CoverViewer(
        imageProvider: imageProvider,
        title: comic.title,
        heroTag: _coverHeroTag,
      ),
    );
  }

  void _saveCover(BuildContext context) async {
    try {
      final imageProvider = CachedImageProvider(
        widget.cover ?? comic.cover,
        sourceKey: comic.sourceKey,
        cid: comic.id,
      );

      final imageStream = imageProvider.resolve(const ImageConfiguration());
      final completer = Completer<Uint8List>();

      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool _) async {
          imageStream.removeListener(listener);
          final byteData = await info.image.toByteData(
            format: ImageByteFormat.png,
          );
          if (byteData != null) {
            completer.complete(byteData.buffer.asUint8List());
          } else {
            completer.completeError("encode cover failed");
          }
        },
        onError: (e, st) {
          imageStream.removeListener(listener);
          completer.completeError(e, st);
        },
      );
      imageStream.addListener(listener);

      final data = await completer.future;
      final fileType = detectFileType(data);
      await saveFile(filename: "cover${fileType.ext}", data: data);
    } catch (e) {
      if (context.mounted) {
        context.showMessage(message: friendlyError(e));
      }
    }
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.text,
    required this.onPressed,
    this.onLongPressed,
    this.activeIcon,
    this.isActive,
    this.isLoading,
    this.iconColor,
    this.vertical = false,
  });

  final Widget icon;

  final Widget? activeIcon;

  final bool? isActive;

  final String text;

  /// 传 null 即为「状态 chip」：保留外形但不可点（如整本已下载后的「已下载」）。
  final void Function()? onPressed;

  final bool? isLoading;

  final Color? iconColor;

  final void Function()? onLongPressed;

  /// 手机端去框模式：透明底、图标在上 + 文字在下，仅点击/悬停浮现柔和圆角底。
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final active = isActive ?? false;
    final tapHandler = onPressed == null
        ? null
        : () {
            if (!(isLoading ?? false)) {
              onPressed!();
            }
          };

    if (vertical) {
      final resolvedIconColor = active
          ? kcBrandAdaptive(context)
          : (iconColor ?? cs.onSurface);
      final resolvedTextColor = active
          ? kcBrandAdaptive(context)
          : cs.onSurfaceVariant;
      return InkWell(
        onTap: tapHandler,
        onLongPress: onLongPressed,
        borderRadius: BorderRadius.circular(kcRadius10),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: kcSpaceSm,
            horizontal: kcSpaceXs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme.merge(
                data: IconThemeData(size: 21, color: resolvedIconColor),
                child: (isLoading ?? false)
                    ? const KcInlineSpinner(size: 20)
                    : (active ? (activeIcon ?? icon) : icon),
              ),
              const SizedBox(height: kcSpaceXs),
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: kcCaption,
                  fontWeight: FontWeight.w500,
                  color: resolvedTextColor,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: kcSpaceXs,
        vertical: kcSpace6,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kcRadius18),
        border: Border.all(color: kcHairlineColor(context), width: kcHairline),
      ),
      child: InkWell(
        onTap: tapHandler,
        onLongPress: onLongPressed,
        borderRadius: BorderRadius.circular(kcRadius18),
        child: IconTheme.merge(
          data: IconThemeData(size: 20, color: iconColor),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLoading ?? false)
                const KcInlineSpinner(size: 20)
              else
                active ? (activeIcon ?? icon) : icon,
              const SizedBox(width: kcSpaceSm),
              Text(text),
            ],
          ).paddingHorizontal(kcSpaceMd),
        ),
      ),
    );
  }
}

class _SelectDownloadChapter extends StatefulWidget {
  const _SelectDownloadChapter(this.eps, this.finishSelect, this.downloadedEps);

  final List<String> eps;
  final void Function(List<int>) finishSelect;
  final List<int> downloadedEps;

  @override
  State<_SelectDownloadChapter> createState() => _SelectDownloadChapterState();
}

class _SelectDownloadChapterState extends State<_SelectDownloadChapter> {
  List<int> selected = [];

  @override
  Widget build(BuildContext context) {
    // 不能用 Scaffold：浮层给的是**只带 maxHeight** 的宽松约束，Scaffold 会
    // 直接吃掉 maxHeight（= 屏高 82%），于是只有 6 章的列表下面留出一大片
    // 空白、底栏被顶到最底下。改成透明 Material + mainAxisSize.min，卡片
    // 高度跟着内容走，超过上限才由内部列表滚动。
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题栏不再借用 Appbar：Appbar 的栏高是 `56 + context.padding.top`
          // 并且还 paddingTop(context.padding.top)，在悬浮卡片上会凭空多出一段
          // 状态栏高度的空白、把标题往下推。这里用与 ContentDialog 完全一致的
          // 轻量标题栏，零系统留白。
          //
          // 取消放在标题栏右侧（模态面板的惯例位置），不再用 ×：× 是纯图标、
          // 语义不明确，文字「取消」一眼就是出口。底部只留两个动作，小屏上也
          // 不会把「下载全部 (N)」挤成省略号。
          Padding(
            padding: const EdgeInsets.fromLTRB(kcSpaceLg, 6, kcSpaceSm, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "Download".tl,
                    style: TextStyle(
                      fontSize: kcTitleLarge,
                      fontWeight: FontWeight.w700,
                      color: context.colorScheme.onSurface,
                      height: 1.3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Button.text(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm),
                  onPressed: () => context.pop(),
                  child: Text(
                    "Cancel".tl,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _buildSummary(),
          // loose + shrinkWrap：内容不满一屏时按内容高度收拢；超过浮层上限时
          // 由外层 maxHeight 截住，列表自身滚动。
          Flexible(
            fit: FlexFit.loose,
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: widget.eps.length,
              itemBuilder: (context, i) {
                final cs = context.colorScheme;
                final isDownloaded = widget.downloadedEps.contains(i);
                final isSelected = selected.contains(i);
                // 已下载的章不是「候选项」。旧版给它 value:true + onChanged:null，
                // 画出来是一个勾选且禁用的框 —— 和用户自己勾的那一行长得一模一样，
                // 分不清哪些是自己选的、哪些本来就有；而「下载选中」又会把已下载
                // 的排除掉，外观和行为对不上。现在已下载改成右侧文字标签。
                if (isDownloaded) {
                  return KcListTile(
                    enabled: false,
                    showDivider: false,
                    title: Text(
                      widget.eps[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KcIcon(
                          Symbols.check_rounded,
                          size: 14,
                          color: cs.outline,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          "Downloaded".tl,
                          style: TextStyle(
                            fontSize: kcCaption,
                          ).withColor(cs.outline),
                        ),
                      ],
                    ),
                  );
                }
                return ColoredBox(
                  // 勾选行给一层极浅的主色底，长列表里一眼能看出自己勾了哪几行。
                  color: isSelected
                      ? kcAccentColor(context).withValues(alpha: 0.10)
                      : Colors.transparent,
                  child: CheckboxListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: kcSpaceLg,
                    ),
                    title: Text(
                      widget.eps[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: isSelected,
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          selected.add(i);
                        } else {
                          selected.remove(i);
                        }
                      });
                    },
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceMd,
              kcSpaceLg,
              kcSpaceLg,
            ),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: kcHairlineColor(context),
                  width: kcHairline,
                ),
              ),
            ),
            child: Row(
              children: [
                // 取消已经在标题栏右上，底部只留两个下载动作（小屏更宽松）。
                Expanded(
                  child: Button.normal(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
                    color: context.colorScheme.surfaceContainerHigh,
                    onPressed: () {
                      var res = <int>[];
                      for (int i = 0; i < widget.eps.length; i++) {
                        if (!widget.downloadedEps.contains(i)) {
                          res.add(i);
                        }
                      }
                      // 整本已下完时 res 为空：不关面板、不建 0 章节的空任务，
                      // 但要给一句反馈 —— 否则按钮看着是灰的、点下去毫无反应。
                      if (res.isEmpty) {
                        App.rootContext.showMessage(
                          message: "The comic is downloaded".tl,
                        );
                        return;
                      }
                      widget.finishSelect(res);
                      context.pop();
                    },
                    child: Text(
                      "${"Download All".tl} (${widget.eps.length - widget.downloadedEps.length})",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcBody,
                        fontWeight: FontWeight.w500,
                        color:
                            (widget.eps.length - widget.downloadedEps.length) ==
                                0
                            ? context.colorScheme.onSurface.withValues(
                                alpha: 0.38,
                              )
                            : context.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: kcSpaceMd),
                Expanded(
                  child: Button.filled(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
                    onPressed: () {
                      if (selected.isEmpty) return;
                      widget.finishSelect(selected);
                      context.pop();
                    },
                    color: selected.isEmpty
                        ? context.colorScheme.onSurface.withValues(alpha: 0.08)
                        : null,
                    child: Text(
                      "${"Download Selected".tl} (${selected.length})",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcBody,
                        fontWeight: FontWeight.w600,
                        color: selected.isEmpty
                            ? context.colorScheme.onSurface.withValues(
                                alpha: 0.38,
                              )
                            : kcOnAccent(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 顶部计数条：勾了几章、本来有几章。列表几百行时，没有这行计数就只能靠
  /// 数勾选框知道自己选了多少，按钮上的数字也失去了对照。
  Widget _buildSummary() {
    final cs = context.colorScheme;
    final downloaded = widget.downloadedEps.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, 10, kcSpaceLg, 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.6),
            width: 0.5,
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            "@n selected".tlParams({'n': "${selected.length}"}),
            style: TextStyle(
              fontSize: kcCaption,
            ).withColor(cs.onSurfaceVariant),
          ),
          const Spacer(),
          if (downloaded > 0)
            Text(
              "@n downloaded".tlParams({'n': "$downloaded"}),
              style: TextStyle(fontSize: kcCaption).withColor(cs.outline),
            ),
        ],
      ),
    );
  }
}

class _ComicPageLoadingPlaceHolder extends StatelessWidget {
  const _ComicPageLoadingPlaceHolder({
    this.cover,
    this.title,
    required this.sourceKey,
    required this.cid,
    this.heroID,
    this.heroTag,
  });

  final String? cover;

  final String? title;

  final String sourceKey;

  final String cid;

  final int? heroID;

  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    // 骨架屏占位块使用中性容器色（surfaceContainerHighest 本身为中性灰，不受
    // 主题色影响而偏蓝/偏紫），同时随主题/AMOLED 自动适配，避免硬编码色差。
    final neutralPlaceholder = context.colorScheme.surfaceContainerHighest;
    final softPlaceholder = neutralPlaceholder.withValues(alpha: 0.55);

    Widget buildContainer(
      double? width,
      double? height, {
      Color? color,
      double? radius,
    }) {
      return Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: color ?? neutralPlaceholder,
          borderRadius: BorderRadius.circular(radius ?? 4),
        ),
      );
    }

    return Shimmer(
      color: context.isDarkMode ? Colors.grey.shade600 : Colors.white,
      enabled: !kcReduceMotion(context),
      child: Column(
        children: [
          Appbar(
            title: Text(""),
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  // 头部：与真实布局一致 —— 左封面 104×144，右侧标题 / 作者 /
                  // 来源 / 更新时间 / 两行简介预览。
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        buildImage(context, neutralPlaceholder),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (title != null)
                                Text(
                                  title ?? "",
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: kcSectionTitle),
                                )
                              else ...[
                                buildContainer(double.infinity, 22),
                                const SizedBox(height: 6),
                                buildContainer(140, 22),
                              ],
                              const SizedBox(height: 10),
                              buildContainer(96, 13),
                              const SizedBox(height: 8),
                              buildContainer(64, 12),
                              const SizedBox(height: 10),
                              buildContainer(128, 12),
                              const SizedBox(height: 10),
                              buildContainer(double.infinity, 11),
                              const SizedBox(height: 6),
                              buildContainer(180, 11),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: kcSpaceMd),
                  // 主 CTA（通栏胶囊）+ 下方 6 个等距动作（图标 + 标签）。
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                    child: buildContainer(
                      double.infinity,
                      kcMinTapTarget,
                      radius: kcPillRadius,
                      color: softPlaceholder,
                    ),
                  ),
                  const SizedBox(height: kcSpaceMd),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
                    child: Row(
                      children: [
                        for (var i = 0; i < 6; i++)
                          Expanded(
                            child: Column(
                              children: [
                                buildContainer(22, 22, radius: 11),
                                const SizedBox(height: 6),
                                buildContainer(26, 9),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: kcSpaceLg),
                  // 信息卡：整块圆角卡 + 内部三行「类目 + 值」。
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(kcSpaceLg),
                      decoration: BoxDecoration(
                        color: softPlaceholder,
                        borderRadius: BorderRadius.circular(kcRadius22),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          buildContainer(56, 16),
                          const SizedBox(height: kcSpaceMd),
                          for (var i = 0; i < 3; i++) ...[
                            Row(
                              children: [
                                buildContainer(
                                  40,
                                  12,
                                  color: neutralPlaceholder,
                                ),
                                const SizedBox(width: kcSpaceMd),
                                buildContainer(
                                  72 + i * 22.0,
                                  14,
                                  color: neutralPlaceholder,
                                ),
                              ],
                            ),
                            if (i < 2) const SizedBox(height: kcSpaceMd),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: kcSpaceLg),
                  // 章节区：标题行 + 2 列章节格。
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                    child: Row(
                      children: [
                        buildContainer(84, 18),
                        const Spacer(),
                        buildContainer(64, 28, radius: kcPillRadius),
                      ],
                    ),
                  ),
                  const SizedBox(height: kcSpaceMd),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                    child: Column(
                      children: [
                        for (var i = 0; i < 3; i++) ...[
                          Row(
                            children: [
                              Expanded(
                                child: buildContainer(
                                  double.infinity,
                                  52,
                                  radius: kcRadius16,
                                  color: softPlaceholder,
                                ),
                              ),
                              const SizedBox(width: kcSpaceSm),
                              Expanded(
                                child: buildContainer(
                                  double.infinity,
                                  52,
                                  radius: kcRadius16,
                                  color: softPlaceholder,
                                ),
                              ),
                            ],
                          ),
                          if (i < 2) const SizedBox(height: kcSpaceSm),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const SlowLoadingHint(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildImage(BuildContext context, Color placeholderColor) {
    Widget child;
    if (cover != null) {
      child = AnimatedImage(
        image: CachedImageProvider(cover!, sourceKey: sourceKey, cid: cid),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
      );
    } else {
      child = const SizedBox();
    }

    return Hero(
      tag: heroTag ?? "cover$heroID",
      child: Container(
        decoration: BoxDecoration(
          color: placeholderColor,
          borderRadius: BorderRadius.circular(kcCardRadius),
          boxShadow: [
            BoxShadow(
              color: context.colorScheme.outlineVariant,
              blurRadius: 1,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        height: 144,
        width: 144 * 0.72,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// 详情页的「下载中」任务卡。
///
/// 旧实现是一条 11px 文字 + 通栏 4dp 进度线，线直接压在卡片下边框上：线色取
/// `tertiary`（本主题下是酱紫色）既和下载页的 `primary` 进度色撞不上，通栏使
/// 进度条看起来像卡片渲染溢出的下边框，而右侧一大片空白既没有信息也没有操作。
///
/// 现在与 [_ContinueReadingCard] 同构：40dp 前导圆钮 + 双行文字 + 右侧百分比 +
/// 内缩 3dp 细线。层级靠"描边卡片 + primaryContainer 圆钮"低一档，不抢主阅读
/// 入口。卡片整块可点 → 打开下载队列（取消/置顶等破坏性操作留在那页）。
class _DownloadStatusCard extends StatelessWidget {
  const _DownloadStatusCard({required this.task, required this.onOpenQueue});

  final DownloadTask task;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = task.progress.clamp(0.0, 1.0).toDouble();
    final failed = task.isError;
    // 只把"用户主动暂停"算暂停。排队中的任务 isPaused 也是 true（它等于
    // !_isRunning），当成暂停会显示「已暂停」，而它其实只是在队列里等。
    final paused = task.isPaused && task.pausedByUser && !failed;

    // 进度色与下载队列页对齐（primary）；失败转 error，暂停时降透明度表达
    // "停住了"，而不是换一个色系让人以为下载被取消。
    final barColor = failed
        ? cs.error
        : paused
        ? kcAccentColor(context).withValues(alpha: 0.45)
        : kcAccentColor(context);

    final title = failed ? 'Download failed'.tl : 'Downloading'.tl;

    // 副标题只陈述一次状态：失败给原因，暂停给状态词，正常给「图数 · 速度」。
    // task.message 在图片任务里是 "128/240"，打包阶段是 "Packaging..."。
    String? subtitle;
    if (failed) {
      final msg = task.message.trim();
      subtitle = msg.isEmpty ? null : msg;
    } else if (paused) {
      subtitle = 'Paused'.tl;
    } else {
      final parts = <String>[
        if (task.message.trim().isNotEmpty) task.message.trim(),
        if (task.speed > 0) '${bytesToReadableString(task.speed)}/s',
      ];
      subtitle = parts.isEmpty ? null : parts.join(' · ');
    }

    return Material(
      color: cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kcRadius16),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: InkWell(
        onTap: onOpenQueue,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(kcSpaceMd, 10, kcSpaceSm, 0),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: failed
                          ? cs.errorContainer
                          : cs.surfaceContainerLow,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        failed
                            ? Symbols.priority_high_rounded
                            : paused
                            ? Symbols.pause_rounded
                            : Symbols.download_rounded,
                        size: 21,
                        color: failed
                            ? cs.onErrorContainer
                            : kcBrandAdaptive(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: kcBody,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            // 百分比等宽数字：进度跳动时右边缘不左右抖。
                            Text(
                              "${(pct * 100).toInt()}%",
                              style: TextStyle(
                                fontSize: kcBody,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w500,
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  // 只放"可逆"的暂停/继续；取消会删掉已下好的章节，不放这里。
                  _DownloadIconButton(
                    icon: failed
                        ? Symbols.refresh_rounded
                        : paused
                        ? Symbols.play_arrow_rounded
                        : Symbols.pause_rounded,
                    tooltip: failed
                        ? 'Resume'.tl
                        : paused
                        ? 'Resume'.tl
                        : 'Pause'.tl,
                    onPressed: () {
                      if (failed || paused) {
                        task.resume();
                      } else {
                        task.pause();
                      }
                    },
                  ),
                ],
              ),
            ),
            // 细线内缩 12dp、圆头收尾，和文字左边缘对齐；不做通栏出血，
            // 否则会和卡片下边框糊成一条。
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceMd,
                kcSpaceSm,
                kcSpaceMd,
                10,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(kcPillRadius),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: pct),
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => LayoutBuilder(
                    builder: (context, constraints) {
                      final full = constraints.maxWidth;
                      return Stack(
                        children: [
                          Container(
                            height: 3,
                            width: full,
                            color: cs.onSurface.withValues(alpha: 0.08),
                          ),
                          Container(
                            height: 3,
                            width: full * value,
                            color: barColor,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 卡内的小图标按钮：36dp 命中区（配合整卡 40dp 圆钮不至于过密），
/// 无背景、仅 onSurfaceVariant 色，避免在卡片里再长出一颗按钮。
class _DownloadIconButton extends StatelessWidget {
  const _DownloadIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 20),
      color: context.colorScheme.onSurfaceVariant,
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      style: IconButton.styleFrom(
        foregroundColor: context.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
