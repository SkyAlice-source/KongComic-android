import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/components/scroll_top_fab.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/global_state.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/res.dart';
import 'package:kong_comic/pages/comic_source_page.dart';
import 'package:kong_comic/pages/settings/settings_page.dart';
import 'package:kong_comic/pages/explore/recommend_grid.dart';
import 'package:kong_comic/pages/favorites/recommend_basis.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/translations.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage>
    with
        TickerProviderStateMixin,
        AutomaticKeepAliveClientMixin<ExplorePage>,
        AutoListenMixin {
  late TabController controller;

  // 上滑（回顶方向）时露出，静止 2.2s 后由 AutoHideValueNotifier 自动收起。
  final showFB = AutoHideValueNotifier(false);

  double location = 0;

  late List<String> pages;

  /// tab 栏实际渲染的 key 序列：开启推荐且确有推荐依据时，第一个是
  /// [kRecommendTabKey]（推荐），其后才是各探索页标题。
  late List<String> tabKeys;

  List<String> computeTabKeys(List<String> explorePages) {
    final showRecommend =
        appdata.settings['showRecommendOnExplore'] != false &&
        computeRecommendBasis() != null;
    return showRecommend ? [kRecommendTabKey, ...explorePages] : explorePages;
  }

  void onSettingsChanged() {
    var explorePages = List<String>.from(
      appdata.settings["explore_pages"] ?? [],
    );
    var all = ComicSource.enabled()
        .map((e) => e.explorePages)
        .expand((e) => e.map((e) => e.title))
        .toList();
    explorePages = explorePages.where((e) => all.contains(e)).toList();
    _sortBySourceOrder(explorePages);
    final newKeys = computeTabKeys(explorePages);
    if (!explorePages.isEqualTo(pages) || !newKeys.isEqualTo(tabKeys)) {
      setState(() {
        pages = explorePages;
        tabKeys = newKeys;
        final old = controller;
        old.removeListener(_onTabChanged);
        controller = TabController(length: tabKeys.length, vsync: this);
        controller.addListener(_onTabChanged);
        // 旧 controller 必须 dispose：TabController 内部持有一个
        // AnimationController + Ticker，光是 removeListener 不会释放，
        // 每改一次探索页配置就漏一个。
        old.dispose();
      });
    }
  }

  /// Sorts explore-page titles by their owning source's position in
  /// [sourceOrder], preserving relative order within the same source.
  void _sortBySourceOrder(List<String> list) {
    final order = appdata.settings['sourceOrder'];
    // List.sort 不是稳定排序，同一源下的多个探索页必须用原始下标兜底，
    // 否则它们之间每次启动都可能换位置（与分类页同一处理）。
    final originalIndex = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      originalIndex.putIfAbsent(list[i], () => i);
    }
    int orderOf(String title) {
      for (var s in ComicSource.enabled()) {
        if (s.explorePages.any((e) => e.title == title)) {
          if (order is List) {
            final i = order.indexOf(s.key);
            if (i != -1) return i;
          }
          return 1 << 30;
        }
      }
      return 1 << 30;
    }

    list.sort((a, b) {
      final bySource = orderOf(a).compareTo(orderOf(b));
      if (bySource != 0) return bySource;
      return (originalIndex[a] ?? 0).compareTo(originalIndex[b] ?? 0);
    });
  }

  void onNaviItemTapped(int index) {
    // The bottom bar is Categories(0) / Favorites(1) / Home(2) / Explore(3) /
    // History(4), so this page is 3 — the old `index == 2` check both
    // swallowed the "tap the current tab again to scroll to top" gesture and
    // ran the body when the *Home* tab was tapped instead.
    if (index != 3) return;
    if (tabKeys.isEmpty) return;
    final page = controller.index;
    if (page < 0 || page >= tabKeys.length) return;
    // `find` throws when the page state has not registered yet (e.g. the tab
    // was never built); use the nullable variant and skip quietly.
    _scrollTabToTop(tabKeys[page]);
  }

  /// 把当前 tab 滚回顶部；推荐 tab 与普通探索页分别查找各自的 State，
  /// `findOrNull` 在状态尚未注册时返回 null，静默跳过。
  void _scrollTabToTop(String tabKey) {
    if (tabKey == kRecommendTabKey) {
      GlobalState.findOrNull<ExploreRecommendPageState>(tabKey)?.toTop();
      return;
    }
    GlobalState.findOrNull<_SingleExplorePageState>(tabKey)?.toTop();
  }

  /// 发现页右上「添加」的真实意图是「添加漫画源」，而不是在已装源里勾选探索页 tab。
  /// 探索页 tab 的勾选管理仍保留在「设置 → 探索 → Explore Pages」。
  void addComicSource() {
    context.to(() => const ComicSourcePage());
  }

  NaviPaneState? naviPane;

  @override
  void initState() {
    pages = List<String>.from(appdata.settings["explore_pages"]);
    var all = ComicSource.enabled()
        .map((e) => e.explorePages)
        .expand((e) => e.map((e) => e.title))
        .toList();
    pages = pages.where((e) => all.contains(e)).toList();
    _sortBySourceOrder(pages);
    tabKeys = computeTabKeys(pages);
    controller = TabController(length: tabKeys.length, vsync: this);
    // 推荐页内容固定一屏、右下角还有「换一批」刷新按钮，不需要回顶 FAB；
    // 监听 tab 切换以便及时隐藏/恢复。
    controller.addListener(_onTabChanged);
    listen(appdata.settings, onSettingsChanged);
    NaviPane.of(context).addNaviItemTapListener(onNaviItemTapped);
    super.initState();
  }

  @override
  void didChangeDependencies() {
    naviPane = NaviPane.of(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    controller.removeListener(_onTabChanged);
    controller.dispose();
    showFB.dispose();
    naviPane?.removeNaviItemTapListener(onNaviItemTapped);
    super.dispose();
  }

  void _onTabChanged() {
    if (controller.indexIsChanging) {
      setState(() {});
    }
  }

  void refresh() {
    String pageId = tabKeys[controller.index];
    if (pageId == kRecommendTabKey) {
      GlobalState.findOrNull<ExploreRecommendPageState>(pageId)?.refresh();
      return;
    }
    GlobalState.findOrNull<_SingleExplorePageState>(pageId)?.refresh();
  }

  Widget buildFAB() => ScrollTopFab(
    avoidNavBar: true,
    heroTag: 'exploreScrollTopFab',
    onPressed: () {
      _scrollTabToTop(tabKeys[controller.index]);
    },
  );

  Tab buildTab(String i) {
    if (i == kRecommendTabKey) {
      return Tab(text: "Recommended".tl, key: Key(i));
    }
    // 用 firstWhereOrNull：源被禁用/删除后，settings 回调与本次 rebuild 之间
    // 存在一帧用旧 tabKeys 渲染的时间窗，firstWhere 会在这一帧抛 StateError。
    final comicSource = ComicSource.enabled().firstWhereOrNull(
      (e) => e.explorePages.any((e) => e.title == i),
    );
    if (comicSource == null) {
      return Tab(text: i.tl, key: Key(i));
    }
    return Tab(text: i.ts(comicSource.key), key: Key(i));
  }

  Widget buildBody(String i) {
    final canvasColor = Theme.of(context).scaffoldBackgroundColor;
    if (i == kRecommendTabKey) {
      return Material(
        color: canvasColor,
        child: ThinProgressScope.enabledScope(
          child: ExploreRecommendPage(
            key: const PageStorageKey(kRecommendTabKey),
          ),
        ),
      );
    }
    return Material(
      color: canvasColor,
      child: ThinProgressScope.enabledScope(
        child: _SingleExplorePage(i, key: PageStorageKey(i)),
      ),
    );
  }

  Widget buildEmpty() {
    if (ComicSource.isEmpty) {
      return EmptyState(
        title: "No Explore Pages".tl,
        subtitle: "Please add some comic sources first".tl,
        actionLabel: "Manage".tl,
        onAction: () => context.to(() => const ComicSourcePage()),
      );
    }
    return EmptyState(
      title: "No Explore Pages".tl,
      subtitle: "Please check your source settings".tl,
      actionLabel: "Manage".tl,
      onAction: () => showPopUpWidget(App.rootContext, setExplorePagesWidget()),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // 判断「有没有 tab」要用 tabKeys 而不是 pages：推荐 tab 不在 pages 里，
    // 用户把探索页全关、但没关「在发现页显示推荐」时，tabKeys 是
    // [recommend] 而 pages 为空 —— 以前这里会整页盖成「无探索页」，
    // 推荐内容永远进不去。
    if (tabKeys.isEmpty) {
      return buildEmpty();
    }

    Widget tabBar = Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: AppTabBar(
        key: PageStorageKey(tabKeys.toString()),
        tabs: tabKeys.map((e) => buildTab(e)).toList(),
        controller: controller,
        actionButton: TabActionButton(
          icon: KcIcon(Symbols.add_circle_rounded, size: 18),
          text: "Add".tl,
          onPressed: addComicSource,
        ),
      ),
    ).paddingTop(context.padding.top);

    return Stack(
      children: [
        Positioned.fill(
          // 与分类页同一套分区：整页从系统返回手势里让出顶部一条带
          // （[kSystemGestureExclusionBand]），带内贴边横滑 = 切探索页，
          // 带下贴边横滑 = 系统返回（滑动退出）。
          child: SystemGestureExclusion(
            enabled: NaviPane.of(context).isRootTabPage,
            excludeHeight: kSystemGestureExclusionBand,
            child: Column(
              children: [
                tabBar,
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notifications) {
                      // 横向滚动（手滑切页 / 点 Tab 的程序化过渡）一律把回顶按钮
                      // 显出来：换了一页，原来的纵向偏移基准已经无意义。
                      if (notifications.metrics.axis == Axis.horizontal) {
                        if (!showFB.value) {
                          showFB.value = true;
                        }
                        return true;
                      }

                      var current = notifications.metrics.pixels;
                      var overflow = notifications.metrics.outOfRange;
                      if (current > location && current != 0 && showFB.value) {
                        showFB.value = false;
                      } else if ((current < location - 50 || current == 0) &&
                          !showFB.value) {
                        showFB.value = true;
                      }
                      if ((current > location || current < location - 50) &&
                          !overflow) {
                        location = current;
                      }
                      return false;
                    },
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      // 手指横滑切探索页**重新打开**：边缘冲突已由上面那条
                      // 手势排除带解决，顶部条带内贴边起手也只会切页。
                      child: TabBarView(
                        controller: controller,
                        children: tabKeys.map((e) => buildBody(e)).toList(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 16,
          // 与历史页对齐：ScrollTopFab(avoidNavBar:true) 已在内部加 bottomBarHeight
          // 抬升，这里只留 endFloat 默认的 16 边距。原 90 会导致发现页 FAB 比
          // 历史页高出一大截（90 + bottomBarHeight vs 16 + bottomBarHeight）。
          bottom: 16,
          // 推荐页同样给回顶按钮：它也是可滚动的（一行 9 本、底部还有「换一批」），
          // 之前为躲「换一批」把它整个藏了，用户能感觉到「这个 tab 少了点什么」。
          child: ValueListenableBuilder<bool>(
            valueListenable: showFB,
            builder: (context, visible, _) => AnimatedSwitcher(
              duration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              reverseDuration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              child: visible ? buildFAB() : const SizedBox(),
              transitionBuilder: (widget, animation) {
                var tween = Tween<Offset>(
                  begin: const Offset(0, 1),
                  end: const Offset(0, 0),
                );
                return SlideTransition(
                  position: tween.animate(animation),
                  child: widget,
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class _SingleExplorePage extends StatefulWidget {
  const _SingleExplorePage(this.title, {super.key});

  final String title;

  @override
  State<_SingleExplorePage> createState() => _SingleExplorePageState();
}

class _SingleExplorePageState extends AutomaticGlobalState<_SingleExplorePage>
    with AutomaticKeepAliveClientMixin<_SingleExplorePage>, AutoListenMixin {
  late final ExplorePageData data;

  late final String comicSourceKey;

  bool _notFound = false;

  bool _wantKeepAlive = true;

  var scrollController = ScrollController();

  VoidCallback? refreshHandler;

  void onSettingsChanged() {
    var explorePages = appdata.settings["explore_pages"];
    if (!explorePages.contains(widget.title)) {
      _wantKeepAlive = false;
      updateKeepAlive();
    }
  }

  @override
  void initState() {
    super.initState();
    for (var source in ComicSource.enabled()) {
      for (var d in source.explorePages) {
        if (d.title == widget.title) {
          data = d;
          comicSourceKey = source.key;
          listen(appdata.settings, onSettingsChanged);
          return;
        }
      }
    }
    listen(appdata.settings, onSettingsChanged);
    // 源已被移除：标记为未找到，build 显示空状态而不是 throw 崩溃
    _notFound = true;
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_notFound) {
      return EmptyState(
        title: "Explore Page Not Found".tl,
        subtitle: "The comic source may have been removed.".tl,
      );
    }
    if (data.loadMultiPart != null) {
      return _MultiPartExplorePage(
        key: const PageStorageKey("comic_list"),
        data: data,
        controller: scrollController,
        comicSourceKey: comicSourceKey,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else if (data.loadPage != null || data.loadNext != null) {
      return ComicList(
        enablePageStorage: true,
        loadPage: data.loadPage,
        loadNext: data.loadNext,
        key: const PageStorageKey("comic_list"),
        controller: scrollController,
        showSourceOnCover: false,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else if (data.loadMixed != null) {
      return _MixedExplorePage(
        data,
        comicSourceKey,
        key: const PageStorageKey("comic_list"),
        controller: scrollController,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else {
      return EmptyState(title: "Empty Page".tl);
    }
  }

  @override
  Object? get key => widget.title;

  @override
  void refresh() {
    refreshHandler?.call();
  }

  @override
  bool get wantKeepAlive => _wantKeepAlive;

  void toTop() {
    if (scrollController.hasClients) {
      scrollController.animateTo(
        scrollController.position.minScrollExtent,
        duration: kcReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
  }
}

class _MixedExplorePage extends StatefulWidget {
  const _MixedExplorePage(
    this.data,
    this.sourceKey, {
    super.key,
    this.controller,
    required this.refreshHandlerCallback,
  });

  final ExplorePageData data;

  final String sourceKey;

  final ScrollController? controller;

  final void Function(VoidCallback c) refreshHandlerCallback;

  @override
  State<_MixedExplorePage> createState() => _MixedExplorePageState();
}

class _MixedExplorePageState
    extends MultiPageLoadingState<_MixedExplorePage, Object> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.refreshHandlerCallback(refresh);
  }

  void refresh() {
    reset();
  }

  Iterable<Widget> buildSlivers(BuildContext context, List<Object> data) sync* {
    List<Comic> cache = [];
    for (var part in data) {
      if (part is ExplorePagePart) {
        if (cache.isNotEmpty) {
          yield SliverGridComics(comics: (cache), showSourceOnCover: false);
          yield const SliverToBoxAdapter(child: Divider());
          cache.clear();
        }
        yield* _buildExplorePagePart(part, widget.sourceKey);
        yield const SliverToBoxAdapter(child: Divider());
      } else {
        cache.addAll(part as List<Comic>);
      }
    }
    if (cache.isNotEmpty) {
      yield SliverGridComics(comics: (cache), showSourceOnCover: false);
    }
  }

  @override
  Widget buildContent(BuildContext context, List<Object> data) {
    return SmoothCustomScrollView(
      // 这个页与 ComicList 共用 `PageStorageKey("comic_list")`（同一个 tab
      // 只渲染其中一个，但 PageStorage 的槽是跨 widget 持久的）。不给本页
      // 滚动视图独立 key，它就会读到 ComicList 写进去的分页状态 Map，触发
      // `readState(...) as double?` 的类型崩溃。参见 comic.dart 的
      // `_ComicGridSkeleton` 同款注释。
      key: const PageStorageKey('mixed_scroll'),
      controller: widget.controller,
      slivers: [
        ...buildSlivers(context, data),
        const SliverListLoadingIndicator(),
      ],
    );
  }

  @override
  Future<Res<List<Object>>> loadData(int page) async {
    var res = await widget.data.loadMixed!(page);
    if (res.error) {
      return res;
    }
    for (var element in res.data) {
      if (element is! ExplorePagePart && element is! List<Comic>) {
        return Res.error("Invalid data returned by the source".tl);
      }
    }
    return res;
  }
}

Iterable<Widget> _buildExplorePagePart(
  ExplorePagePart part,
  String sourceKey,
) sync* {
  Widget buildTitle(ExplorePagePart part) {
    return SliverToBoxAdapter(
      // 分区标题由漫画源直接给出，长度不可控（例如 CCC 追漫台的
      // 「🎃 萬聖節限定 | 今夜來點不一樣的…」）。固定 60dp 高度在大字号下
      // 会竖向裁字，因此只约束最小高度，让内容自己撑开。
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kcRowInsetH, kcSpaceMd, kcRowInsetH, kcSpaceMd),
          child: Row(
            children: [
              // 不给 Text 宽度约束时，超长标题会把右侧「View more」挤出屏幕，
              // debug 包还会画出黄黑斜纹的 RIGHT OVERFLOWED 标记。宽度交给
              // Expanded，单行省略；长按可看完整标题。
              Expanded(
                child: Tooltip(
                  message: part.title,
                  child: Text(
                    part.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: kcTitleLarge,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (part.viewMore != null) ...[
                const SizedBox(width: kcSpaceSm),
                Button.text(
                  onPressed: () {
                    var context = App.mainNavigatorKey!.currentContext!;
                    part.viewMore!.jump(context);
                  },
                  child: Text("View more".tl),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget buildComics(ExplorePagePart part) {
    return SliverGridComics(comics: part.comics, showSourceOnCover: false);
  }

  yield buildTitle(part);
  yield buildComics(part);
}

class _MultiPartExplorePage extends StatefulWidget {
  const _MultiPartExplorePage({
    super.key,
    required this.data,
    required this.controller,
    required this.comicSourceKey,
    required this.refreshHandlerCallback,
  });

  final ExplorePageData data;

  final ScrollController controller;

  final String comicSourceKey;

  final void Function(VoidCallback c) refreshHandlerCallback;

  @override
  State<_MultiPartExplorePage> createState() => _MultiPartExplorePageState();
}

class _MultiPartExplorePageState extends State<_MultiPartExplorePage> {
  late final ExplorePageData data;

  List<ExplorePagePart>? parts;

  bool loading = true;

  String? message;

  Map<String, dynamic> get state => {
    "loading": loading,
    "message": message,
    "parts": parts,
  };

  void restoreState(dynamic state) {
    if (state == null) return;
    loading = state["loading"];
    message = state["message"];
    parts = state["parts"];
  }

  void storeState() {
    PageStorage.of(context).writeState(context, state);
  }

  void refresh() {
    setState(() {
      loading = true;
      message = null;
      parts = null;
    });
    storeState();
  }

  @override
  void initState() {
    super.initState();
    data = widget.data;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    restoreState(PageStorage.of(context).readState(context));
    widget.refreshHandlerCallback(refresh);
  }

  /// 正在飞的加载任务。`load()` 在 build 里被调用（`loading == true` 分支），
  /// 每次 rebuild 都会再进来一次，以前没有去重 —— 一次加载会发出多个重复请求。
  Future<void>? _inflight;

  void load() {
    if (_inflight != null) return;
    _inflight = _doLoad().whenComplete(() => _inflight = null);
  }

  Future<void> _doLoad() async {
    Res<List<ExplorePagePart>> res;
    try {
      res = await data.loadMultiPart!();
    } catch (e) {
      // 源脚本抛异常时，以前 loading 永远收不回来，界面一直转圈。
      res = Res<List<ExplorePagePart>>.error(friendlyError(e));
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      if (res.error) {
        message = rawSourceError(res.errorMessage);
      } else {
        parts = res.data;
      }
    });
    storeState();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      load();
      return const KcPageLoading();
    } else if (message != null) {
      final msg = message!;
      final source = ComicSource.find(widget.comicSourceKey);
      if (source != null && source.account != null && isAuthError(msg)) {
        return NetworkError(
          message: "Log in to @source to view this content.".tlParams({
            "source": source.name,
          }),
          retry: () {
            setState(() {
              loading = true;
              message = null;
            });
          },
          withAppbar: false,
          action: Button.filled(
            onPressed: () async {
              await navigateToSourceLogin(context, source);
              if (mounted) {
                setState(() {
                  loading = true;
                  message = null;
                });
              }
            },
            child: Text("Log in".tl),
          ),
        );
      }
      return NetworkError(
        message: msg,
        retry: () {
          setState(() {
            loading = true;
            message = null;
          });
        },
        withAppbar: false,
      );
    } else {
      return buildPage();
    }
  }

  Widget buildPage() {
    return SmoothCustomScrollView(
      key: const PageStorageKey('scroll'),
      controller: widget.controller,
      slivers: _buildPage().toList(),
    );
  }

  Iterable<Widget> _buildPage() sync* {
    for (var part in parts!) {
      yield* _buildExplorePagePart(part, widget.comicSourceKey);
    }
  }
}
