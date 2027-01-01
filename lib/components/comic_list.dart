part of 'components.dart';

class SliverGridComics extends StatefulWidget {
  const SliverGridComics({
    super.key,
    required this.comics,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.selections,
    this.allFavorite = false,
    this.showSourceOnCover = true,
    this.showBottomSourceDate = false,
    this.badgeAsTopLeftSource = false,
    this.openLocalIfAvailable = false,
  });

  final List<Comic> comics;

  /// favorites folders where all listed comics are already in a favorite
  /// folder). Skips the LocalFavoritesManager lookup.
  final bool allFavorite;

  /// When false, the brief-mode top-right metadata pill is hidden entirely.
  final bool showSourceOnCover;

  /// When true, the brief-mode shows source/date as a bottom pill above the
  /// history progress bar.
  final bool showBottomSourceDate;

  /// When true and [badgeBuilder] returns non-null, use that badge as the
  /// top-left source pill instead of the comic subtitle (author).
  final bool badgeAsTopLeftSource;

  /// When true, tap opens a locally-downloaded copy if available (offline).
  final bool openLocalIfAvailable;

  final Map<Comic, bool>? selections;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  @override
  State<SliverGridComics> createState() => _SliverGridComicsState();
}

class _SliverGridComicsState extends State<SliverGridComics>
    with AutoListenMixin {
  List<Comic> comics = [];
  List<int> heroIDs = [];

  /// Pre-computed favorite status, keyed by comic.id.
  /// Populated by [_precomputeStatus] to avoid per-tile DB lookups in build().
  Map<String, bool> _favoriteStatus = {};

  /// Pre-computed history records, keyed by comic.id.
  /// Populated by [_precomputeStatus] via a single batch SQL query.
  Map<String, History> _historyStatus = {};

  static int _nextHeroID = 0;

  void generateHeroID() {
    heroIDs.clear();
    for (var i = 0; i < comics.length; i++) {
      heroIDs.add(_nextHeroID++);
    }
  }

  /// Batch pre-compute favorite and history status for all visible comics.
  /// Replaces N individual isExist()/find() calls with O(1) HashMap lookups
  /// and a single batch SQL query.
  void _precomputeStatus() {
    _favoriteStatus = {};
    _historyStatus = {};
    if (comics.isEmpty) return;

    bool showFavorite = appdata.settings['showFavoriteStatusOnTile'] == true;
    bool showHistory = appdata.settings['showHistoryStatusOnTile'] == true;

    if (showFavorite) {
      for (var comic in comics) {
        _favoriteStatus[comic.id] =
            widget.allFavorite ||
            LocalFavoritesManager().isExist(
              comic.id,
              ComicType.fromKey(comic.sourceKey),
            );
      }
    }

    if (showHistory) {
      _historyStatus = HistoryManager().findBatch(comics.map((c) => c.id));
    }
  }

  @override
  void didUpdateWidget(covariant SliverGridComics oldWidget) {
    if (!comics.isEqualTo(widget.comics)) {
      comics.clear();
      for (var comic in widget.comics) {
        if (isBlocked(comic) == null) {
          comics.add(comic);
        }
      }
      generateHeroID();
      _precomputeStatus();
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  void initState() {
    for (var comic in widget.comics) {
      if (isBlocked(comic) == null) {
        comics.add(comic);
      }
    }
    generateHeroID();
    _precomputeStatus();
    listen(HistoryManager(), update);
    listen(LocalFavoritesManager(), update);
    super.initState();
  }

  void update() {
    setState(() {
      comics.clear();
      for (var comic in widget.comics) {
        if (isBlocked(comic) == null) {
          comics.add(comic);
        }
      }
      _precomputeStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SliverGridComics(
      comics: comics,
      heroIDs: heroIDs,
      selection: widget.selections,
      onLastItemBuild: widget.onLastItemBuild,
      badgeBuilder: widget.badgeBuilder,
      menuBuilder: widget.menuBuilder,
      onTap: widget.onTap,
      onLongPressed: widget.onLongPressed,
      favoriteStatus: _favoriteStatus,
      historyStatus: _historyStatus,
      allFavorite: widget.allFavorite,
      showSourceOnCover: widget.showSourceOnCover,
      showBottomSourceDate: widget.showBottomSourceDate,
      badgeAsTopLeftSource: widget.badgeAsTopLeftSource,
      openLocalIfAvailable: widget.openLocalIfAvailable,
    );
  }
}

/// 把漫画网格收敛到统一内容列（[kcContentMaxWidth] = 900dp）并居中。
///
/// 方案 E/F 早就把「内容列最大宽度」定成了令牌，但只有主页 / 历史 / 设置真正
/// 用了它；分类 / 发现 / 收藏 / 搜索 / 本地这些「网格页」一直满宽渲染 ——
/// 平板 2560dp 会被切成 12 列、封面小到看不清，与主页的 900dp 单列并排时
/// 一眼就是两套版式。这里在两个网格出口（普通网格与分页网格）统一收口。
///
/// 用 [SliverLayoutBuilder] 而不是 `MediaQuery.sizeOf`：网格也可能落在双栏 /
/// 弹层这类「窗口宽 ≠ 可用宽」的容器里，只有 SliverConstraints 是准的。
///
/// 手机竖屏 crossAxisExtent < 900 → padding 恒为 0，与改动前逐像素一致。
Widget _kcCenteredGridSliver(Widget grid) {
  return SliverLayoutBuilder(
    builder: (context, constraints) {
      final extent = constraints.crossAxisExtent;
      final pad = (extent - kcPageContentWidth(extent)) / 2;
      if (pad <= 0) return grid;
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        sliver: grid,
      );
    },
  );
}

class _SliverGridComics extends StatelessWidget {
  const _SliverGridComics({
    required this.comics,
    required this.heroIDs,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.selection,
    this.favoriteStatus,
    this.historyStatus,
    this.allFavorite = false,
    this.showSourceOnCover = true,
    this.showBottomSourceDate = false,
    this.badgeAsTopLeftSource = false,
    this.openLocalIfAvailable = false,
  });

  final List<Comic> comics;

  final List<int> heroIDs;

  final Map<Comic, bool>? selection;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  final Map<String, bool>? favoriteStatus;

  final Map<String, History>? historyStatus;

  final bool allFavorite;

  final bool showSourceOnCover;

  final bool showBottomSourceDate;

  final bool badgeAsTopLeftSource;

  final bool openLocalIfAvailable;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appdata.settings,
      builder: (context, _) => _kcCenteredGridSliver(SliverGrid(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index == comics.length - 1) {
            onLastItemBuild?.call();
          }
          var badge = badgeBuilder?.call(comics[index]);
          var isSelected = selection == null
              ? false
              : selection![comics[index]] ?? false;
          var comic = ComicTile(
            comic: comics[index],
            badge: badge,
            menuOptions: menuBuilder?.call(comics[index]),
            onTap: onTap != null
                ? () => onTap!(comics[index], heroIDs[index])
                : null,
            onLongPressed: onLongPressed != null
                ? () => onLongPressed!(comics[index], heroIDs[index])
                : null,
            heroID: heroIDs[index],
            isFavorite: favoriteStatus?[comics[index].id],
            history: historyStatus?[comics[index].id],
            showSourceOnCover: showSourceOnCover,
            showBottomSourceDate: showBottomSourceDate,
            badgeAsTopLeftSource: badgeAsTopLeftSource,
            openLocalIfAvailable: openLocalIfAvailable,
          );
          if (selection == null) {
            return RepaintBoundary(child: comic);
          }
          return _SelectableComicCell(
            key: ValueKey(comics[index].id),
            selected: isSelected,
            child: comic,
          );
        }, childCount: comics.length),
        gridDelegate: SliverGridDelegateWithComics(
                textScale:
                    MediaQuery.textScalerOf(context).scale(kcBody) / kcBody,
              ),
      )),
    );
  }
}

/// 多选态的单元格外观：不占布局的叠加层（overlay）。
///
/// 以前用 `AnimatedContainer(margin: 3, border: 2)` 把 child 包在里面：进入
/// 多选态时封面被内缩约 10dp、退出时又弹回，整屏网格看着像「缩了一下」。
/// 现在 child 用 `Positioned.fill` 直接铺满卡座，选中框 / 染色 / 勾选标全部
/// 叠在它上面，正常态（`RepaintBoundary(child: comic)`）和多选态的卡片尺寸
/// 完全一致，切换零位移。
///
/// 视觉表达仍沿用收藏/历史那套「每本单独边框 + 品牌色勾选标」：由于底色不再
/// 露在封面外圈，改成一层很淡的 secondaryContainer 染色（不会盖掉封面），
/// 边框与勾选标负责确认选中；深色下 secondaryContainer 太接近页面底色，
/// 所以浅/深分别给 0.16 / 0.22 的 alpha。
class _SelectableComicCell extends StatelessWidget {
  const _SelectableComicCell({
    required this.selected,
    required this.child,
    super.key,
  });

  final bool selected;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    return SizedBox.expand(
      child: Stack(
        children: [
          Positioned.fill(child: child),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                decoration: BoxDecoration(
                  color: selected
                      ? cs.secondaryContainer.withValues(
                          alpha: isDark ? 0.22 : 0.16,
                        )
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(kcCardRadius),
                  border: Border.all(
                    color: selected
                        ? kcBrandAdaptive(context)
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
          if (selected)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: kcAccentColor(context),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Icon(
                  Symbols.check_rounded,
                  size: 15,
                  color: kcOnAccent(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// return the first blocked keyword, or null if not blocked
String? isBlocked(Comic item) {
  for (var word in appdata.settings['blockedWords']) {
    // 空串必须跳过：`title.contains("")` 恒为 true，会把整个列表判成「全屏蔽」。
    // 旧版设置页允许空提交，用户数据里可能已经存着空串，这里兜住才能自愈。
    if (word.isEmpty) continue;
    if (item.title.contains(word)) {
      return word;
    }
    if (item.subtitle?.contains(word) ?? false) {
      return word;
    }
    if (item.description.contains(word)) {
      return word;
    }
    for (var tag in item.tags ?? <String>[]) {
      if (tag == word) {
        return word;
      }
      if (tag.contains(':')) {
        tag = tag.split(':')[1];
        if (tag == word) {
          return word;
        }
      }
    }
  }
  return null;
}

/// 网格首屏骨架屏（shimmer），替换裸 spinner，长网格等待不再显空。
class _ComicGridSkeleton extends StatelessWidget {
  const _ComicGridSkeleton();

  @override
  Widget build(BuildContext context) {
    // 列数按**内容区**宽算：宽屏有侧栏时整屏宽会多算列，加载完成的真实
    // 网格换列会横向跳一下。LayoutBuilder 拿到的是父级给的剩余宽度。
    return LayoutBuilder(
      builder: (context, constraints) {
        // 与 SliverGridDelegateWithComics 列数估算接近，占位与真实网格同尺寸
        // 不封顶 6：平板/横屏内容宽超过 900dp 时真实网格本来就有 6+ 列，
        // 骨架封顶会让「加载完成瞬间跳列」。下限 2 防窄屏退化成单列。
        final crossAxisCount =
            math.max(2, (constraints.maxWidth / 150).floor());
        // 弱网时骨架屏也会挂十秒，叠一层慢网络提示，让用户知道不是在卡死。
        // 独立的 PageStorageKey 是**必须**的，不是洁癖：
        // ComicList 会用 `PageStorageKey('comic_list')`（或调用方的 GlobalKey）
        // 把整份分页状态（一个 Map）写进同一个 bucket，而 PageStorage 的槽位
        // 标识只看「到 bucket 为止路径上有哪些 PageStorageKey」，不看 widget
        // 类型。这里不给 key，GridView 的 ScrollPosition 就会去读 ComicList
        // 那个槽，`readState(...) as double?` 拿到 `_Map<String, dynamic>`
        // 直接抛类型错误，整块 body 变成 ErrorWidget（表现为整页空白 + 一行红字：
        // 「type '_Map<String, dynamic>' is not a subtype of type 'double?'」）。
        // 刷新 / 跳到未加载页时骨架屏重建，就是这个崩溃的触发点。
        return SlowLoadingOverlay(
          child: GridView.count(
            key: const PageStorageKey('kc_grid_skeleton'),
            crossAxisCount: crossAxisCount,
            childAspectRatio: 0.7,
            padding: const EdgeInsets.all(kcSpaceMd),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: List.generate(12, (_) => const _ShimmerCard()),
          ),
        );
      },
    );
  }
}

class _ShimmerCard extends StatefulWidget {
  const _ShimmerCard();

  @override
  State<_ShimmerCard> createState() => _ShimmerCardState();
}

class _ShimmerCardState extends State<_ShimmerCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    // 定格在偏亮的一档，静态占位仍然可辨（不暗到像禁用态）。
    value: 0.7,
  );

  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate = !MediaQuery.of(context).disableAnimations;
    if (shouldAnimate == _animating) return;
    _animating = shouldAnimate;
    if (shouldAnimate) {
      _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 0.7;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1.0).animate(_controller),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(kcCardInnerRadius),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            height: 10,
            width: double.infinity,
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(kcRadius4),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class ComicList extends StatefulWidget {
  const ComicList({
    super.key,
    this.loadPage,
    this.loadNext,
    this.leadingSliver,
    this.trailingSliver,
    this.errorLeading,
    this.menuBuilder,
    this.controller,
    this.refreshHandlerCallback,
    this.enablePageStorage = false,
    this.allFavorite = false,
    this.showSourceOnCover = true,
    this.showBottomSourceDate = false,
    this.badgeAsTopLeftSource = false,
    this.openLocalIfAvailable = false,
  });

  final Future<Res<List<Comic>>> Function(int page)? loadPage;

  final Future<Res<List<Comic>>> Function(String? next)? loadNext;

  final Widget? leadingSliver;

  final Widget? trailingSliver;

  final Widget? errorLeading;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final ScrollController? controller;

  final void Function(VoidCallback c)? refreshHandlerCallback;

  final bool enablePageStorage;

  /// When true, every comic is treated as favorited (used by network
  /// favorites folders). Skips the LocalFavoritesManager lookup.
  final bool allFavorite;

  /// When false, the brief-mode top-right metadata pill is hidden entirely.
  final bool showSourceOnCover;

  /// When true, the brief-mode shows source/date as a bottom pill above the
  /// history progress bar.
  final bool showBottomSourceDate;

  /// When true and [badgeBuilder] returns non-null, use that badge as the
  /// top-left source pill instead of the comic subtitle (author).
  final bool badgeAsTopLeftSource;

  /// When true, tap opens a locally-downloaded copy if available (offline).
  final bool openLocalIfAvailable;

  @override
  State<ComicList> createState() => ComicListState();
}

class ComicListState extends State<ComicList> {
  int? _maxPage;

  final Map<int, List<Comic>> _data = {};

  int _page = 1;

  String? _error;

  final Map<int, bool> _loading = {};

  String? _nextUrl;

  late bool enablePageStorage = widget.enablePageStorage;

  /// 滑动列表时把分页胶囊淡出。
  ///
  /// 胶囊是悬浮在网格底部的一层，最后一排封面正好从它下面穿过；划动时它既
  /// 挡内容又跟着手指走，很碍事。手指抬起、滚动停下后再淡入。
  bool _pageBarHidden = false;

  bool _handleScrollNotification(ScrollNotification notification) {
    // 只在「开始滚动」「滚动结束」两个边界各切一次：滚动全过程每帧都会发
    // ScrollUpdateNotification，在那里 setState 等于每帧重建整个网格。
    if (notification is ScrollStartNotification && !_pageBarHidden) {
      setState(() => _pageBarHidden = true);
    } else if (notification is ScrollEndNotification && _pageBarHidden) {
      setState(() => _pageBarHidden = false);
    }
    // 返回 false：继续把通知冒泡给 RefreshIndicator / 外层滚动监听。
    return false;
  }

  Map<String, dynamic> get state => {
    'maxPage': _maxPage,
    'data': _data,
    'page': _page,
    'error': _error,
    'loading': _loading,
    'nextUrl': _nextUrl,
  };

  void restoreState(Object? state) {
    // PageStorage 是按 key 共享的：祖先（TabBar 滚动偏移等）可能往同一个
    // bucket 写过非 Map 值。类型不符时直接丢弃，别让脏状态打挂整页。
    if (state is! Map<String, dynamic> || !enablePageStorage) {
      return;
    }
    _maxPage = state['maxPage'];
    _data.clear();
    final data = state['data'];
    if (data is Map) {
      for (final entry in data.entries) {
        if (entry.key is int && entry.value is List<Comic>) {
          _data[entry.key as int] = List<Comic>.from(entry.value as List<Comic>);
        }
      }
    }
    _page = state['page'] ?? 1;
    _error = state['error'];
    // loading 是瞬态：加载中写进的 true 若被恢复，_loadPage 的
    // `_loading[page] == true` 守卫会让该页永久停在骨架屏，没有任何
    // 代码会再清掉它。
    _loading.clear();
    _nextUrl = state['nextUrl'];
  }

  void storeState() {
    if (enablePageStorage) {
      PageStorage.of(context).writeState(context, state);
    }
  }

  void refresh() {
    _data.clear();
    _page = 1;
    _maxPage = null;
    _error = null;
    _nextUrl = null;
    _loading.clear();
    storeState();
    setState(() {});
  }

  /// 下拉刷新（`RefreshIndicator.onRefresh`）回调。
  ///
  /// 与 [refresh] 的区别：本方法返回「首页加载完成」的 Future，让下拉刷新的
  /// 转圈能正确等到首屏数据回来再收起；[refresh] 是同步清空，供外部按钮 /
  /// 数据变更即时触发、由 build 里的 `_loadPage` 重新拉取。
  ///
  /// 清空后立刻 `await _loadPage(1)`：`setState` 只标记脏、不会同步重建，
  /// 所以这一句的 `_loadPage(1)` 先跑、置上 `_loading[1]=true`；随后重建时
  /// build 里再调 `_loadPage(1)` 会被守卫挡掉，不会双拉。
  Future<void> _handleRefresh() async {
    if (widget.loadPage == null && widget.loadNext == null) return;
    _maxPage = null;
    _data.clear();
    _loading.clear();
    _error = null;
    _nextUrl = null;
    _page = 1;
    storeState();
    setState(() {});
    await _loadPage(1);
    // 列表数据回来了，不等于封面也回来了：失败的封面 State 还活着、[AnimatedImage]
    // 的 key 也没变，不会自己重试 —— 用户下拉了、漫画也刷出来了，缺图仍缺图。
    // 这里给所有失败封面一个统一的重来信号，省掉「重载封面」这种额外按钮。
    CoverBox.refreshAll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    restoreState(PageStorage.of(context).readState(context));
    widget.refreshHandlerCallback?.call(refresh);
  }

  void remove(Comic c) {
    if (_data[_page] == null || !_data[_page]!.remove(c)) {
      for (var page in _data.values) {
        if (page.remove(c)) {
          break;
        }
      }
    }
    setState(() {});
  }

  /// 分页胶囊：`‹  1 / 52 ⌄  ›`，居中的玻璃胶囊。
  ///
  /// 老实现是「84dp 后退按钮 + 页码胶囊 + 84dp 前进按钮」占满一整行，两端固定
  /// 宽度把中间挤成一条缝；跳转还要走「点胶囊 → 弹窗 → 键盘 → 输入 → 确认」。
  /// 后来收成一颗胶囊，但中间那截仍是本地化后的「页面 1 / 52」——中文 / 日文
  /// 一长就把胶囊撑到内容区一半宽，压在最后一行封面上，也和右下角的回顶按钮
  /// 挤在同一排。现在只留数字（`1 / 52`，等宽数字翻页不抖），去掉条内发丝线，
  /// 底色 / 描边与回顶按钮共用 [kcFloatingGlassColors]：两颗控件并排时是同一块
  /// 玻璃上的两个孔位，不是两种材质。
  ///
  /// 箭头统一用中性色而不是「前进=品牌红实心」：分页条只出现在列表底部，
  /// 两颗红按钮同屏太吵，而且它只是导航而不是主 CTA。
  Widget _buildPageSelector() {
    final maxPage = _maxPage;
    // 取数期间在页码后面挂个小转圈，替代原来「整条消失 → 骨架屏」的跳变。
    final loading = _data[_page] == null && _error == null;
    final radius = BorderRadius.circular(kcPillRadius);
    final pill = Container(
      height: kcPagerPillHeight,
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceXs),
      decoration: kcFloatingGlassDecoration(context, borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToolsPillButton(
            icon: Symbols.chevron_left_rounded,
            tooltip: "Previous page".tl,
            // 不按 48dp 撑宽：那一圈多出来的宽度正是胶囊偏长的一半来源。
            // 34dp 见 [kcPagerArrowSize]，仍是一个指腹的触点。
            minSize: kcPagerArrowSize,
            onPressed: _page > 1 ? () => _goToPage(_page - 1) : null,
          ),
          _buildPageLabel(loading: loading),
          ToolsPillButton(
            icon: Symbols.chevron_right_rounded,
            tooltip: "Next page".tl,
            minSize: kcPagerArrowSize,
            onPressed: maxPage == null || _page < maxPage
                ? () => _goToPage(_page + 1)
                : null,
          ),
        ],
      ),
    );
    // 半透明底色必须配一层真模糊：胶囊横在封面上，只降不透明度会让底下那行
    // 书名从胶囊里透出来（"深渊融接 1 / 52" 看着像控件里的字）。滚动时胶囊
    // 本来就是隐藏的，这笔模糊只在静止时生效。
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: pill,
      ),
    );
  }

  Widget _buildPageLabel({required bool loading}) {
    final cs = Theme.of(context).colorScheme;
    final maxPage = _maxPage;
    return InkWell(
      borderRadius: BorderRadius.circular(kcPillRadius),
      onTap: _showPagePicker,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kcSpace6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$_page / ${maxPage ?? '?'}',
              // 屏幕上压成纯数字，读屏仍念完整句子（「页面 1 / 52」）：
              // 视觉短了，语义没丢。
              semanticsLabel: "Page @page / @maxPage".tlParams({
                "page": _page,
                "maxPage": maxPage ?? '?',
              }),
              style: TextStyle(
                fontSize: kcBody,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
                // 等宽数字：「1 / 90」翻到「2 / 90」时胶囊不会左右抖一下。
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: kcSpaceXs),
            if (loading)
              KcInlineSpinner(size: 12, color: cs.onSurfaceVariant)
            else
              KcIcon(Symbols.keyboard_arrow_down_rounded, size: 12, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  /// 跳到 [page] 并清掉错误态。
  ///
  /// 滚动位置不用手动复位：滚动视图挂着 `PageStorageKey('scroll$_page')`，
  /// key 一变整棵子树重建，新页面自然从顶部开始，不会停在上一页的半山腰。
  void _goToPage(int page) {
    final maxPage = _maxPage;
    if (page < 1 || (maxPage != null && page > maxPage) || page == _page) {
      return;
    }
    setState(() {
      _error = null;
      _page = page;
    });
    storeState();
  }

  Future<void> _showPagePicker() async {
    final maxPage = _maxPage;
    // 只有一页时列出来没有意义（错误态下顶部分页条仍会渲染）。
    if (maxPage != null && maxPage < 2) return;
    final picked = maxPage == null
        ? await _showPageInputDialog()
        : await showDialog<int>(
            context: App.rootContext,
            builder: (_) => _PagePickerDialog(current: _page, maxPage: maxPage),
          );
    if (picked != null && mounted) {
      _goToPage(picked);
    }
  }

  /// 源没上报总页数时的兜底：只能输入，不猜。
  Future<int?> _showPageInputDialog() async {
    final controller = TextEditingController(text: "$_page");
    try {
      return await showDialog<int>(
        context: App.rootContext,
        builder: (context) {
          void submit() {
            final page = int.tryParse(controller.text);
            if (page == null || page < 1) {
              // 保持弹窗开着让用户改，而不是关掉再从头点一遍。
              context.showMessage(message: "Invalid page".tl);
              return;
            }
            Navigator.of(context).pop(page);
          }

          return ContentDialog(
            // 不传 headerIcon：纯标题的紧凑头部。页码弹窗的入口就是胶囊上的
            // 「1 / 52」，网格图标是纯装饰，42dp 徽章反而占掉一行的高度。
            title: "Jump to page".tl,
            showClose: false,
            content: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: kcInputDecoration(context, labelText: "Page".tl),
              // 中文 IME 组合态时吞掉回车（数字键盘一般不进组合态，纯兜底）。
              onSubmitted: (_) => kcImeGuardedSubmit(controller, submit),
            ).paddingHorizontal(16),
            actions: [Button.filled(onPressed: submit, child: Text("Jump".tl))],
          );
        },
      );
    } finally {
      Future<void>.delayed(
        const Duration(milliseconds: 350),
        controller.dispose,
      );
    }
  }

  /// 悬浮在屏幕底部上方的翻页胶囊。
  ///
  /// 翻页是这一屏唯一的导航动作，也是最需要「按一下」的动作。放在列表顶部
  /// 意味着大屏单手要换手；放底部后拇指原地就能翻，顺带省掉「滚到底才有
  /// 下一页」的来回。分页条因此只保留这一条，顶部那条已删除。
  ///
  /// 旧实现是「整宽白底 + 顶部发丝线」的贴底栏，和悬浮玻璃 dock 叠成两层，
  /// 页码下半截被 dock 盖住（用户实拍）。中间版改成 Column：胶囊 + 让位
  /// padding 实占一整条底部空间，页面底色把那约 100dp 画成一整片白，胶囊
  /// 看着像「连着一块白色底板」。现在用 Stack 让网格铺满整屏，胶囊只以
  /// [Positioned] 浮在内容上方，列表末尾用等高的 [SliverPadding] 保证最后
  /// 一行仍能滚到胶囊上面来。
  ///
  /// 底栏真实显示条件是 `isRootTabPage && controller.value < 2`
  /// （navigation_bar.dart shouldShowBottomBar）：宽屏侧栏模式
  /// controller.value >= 2 时只有左侧栏、没有悬浮 dock，按 bottomBarHeight
  /// 让位会凭空把胶囊抬高约 100dp。
  double _pageBarBottomInset() {
    final pane = context.findAncestorStateOfType<NaviPaneState>();
    final showDock = pane != null &&
        pane.isRootTabPage &&
        pane.controller.value < 2;
    if (showDock) {
      // bottomBarHeight 已含系统手势区；再补一段呼吸，让胶囊底边完全离开
      // dock 的玻璃体（实测旧版仍重叠约 15dp）。
      //
      // 再加半格高差：回顶按钮 56dp、胶囊 38dp，两者底边对齐时中线差 9dp，
      // 同排一高一低看着像没对齐。抬这 9dp 换来两颗浮件同心。
      final centerAlign = (kcScrollTopFabSize - kcPagerPillHeight) / 2;
      return pane.bottomBarHeight + kcPageBottomGap + centerAlign;
    }
    // 子页面没有 dock：只要避开系统手势区再留一点呼吸。原实现无 dock 也照叠
    // kcPageBottomGap + kcSpaceLg 两段，胶囊下方空出约 56dp 纯白，正是
    // 「连着一大片空白」的另一半来源。
    return context.padding.bottom + kcSpaceSm;
  }

  /// 胶囊本体 + 底部让位，由 [buildPagingMode] 以 [Positioned] 悬浮。
  ///
  /// 不再套 BoxShadow：回顶按钮是 `elevation: 0` 的平片，两颗控件并排时一颗
  /// 带投影一颗不带会像两个年代的组件（DESIGN.md §6 也禁止普通浮层自造阴影）。
  /// 分离感交给玻璃底色 + 发丝描边。
  Widget _buildPageBar() {
    return Padding(
      padding: EdgeInsets.only(bottom: _pageBarBottomInset()),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 右下角那颗 56dp 回顶按钮是页面级 FAB，和胶囊同处一条尾排。给它
          // 留出「直径 + 16dp 边距 + 8dp 呼吸」的均分空间：窄屏或超大字号下
          // 胶囊整体等比缩小，而不是叠到按钮上去。
          final reserved =
              2 * (kcScrollTopFabSize + kcSpaceLg + kcSpaceSm);
          final available = constraints.maxWidth - reserved;
          final pill = _buildPageSelector();
          if (available <= 0) return Center(child: pill);
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: available),
              child: FittedBox(fit: BoxFit.scaleDown, child: pill),
            ),
          );
        },
      ),
    );
  }

  /// 预取下一页。
  ///
  /// 分类页一页要等一次完整的网络往返，老实现点「下一页」必闪一次骨架屏。当前
  /// 页渲染完再悄悄把下一页取下来，翻页基本瞬时。失败保持静默：不写 [_error]，
  /// 用户真翻过去时走正常加载，该提示的错误一条不少。
  void _prefetch(int page) {
    // 总页数未知时不预取：把返回的空页错记成总页数，分页条会凭空多出一页。
    final maxPage = _maxPage;
    if (maxPage == null || page > maxPage) return;
    if (_data[page] != null || _loading[page] == true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final maxPage = _maxPage;
      if (maxPage == null || page > maxPage) return;
      if (_data[page] != null || _loading[page] == true) return;
      _loadPage(page, silent: true);
    });
  }

  Future<void> _loadPage(int page, {bool silent = false}) async {
    if (widget.loadPage == null && widget.loadNext == null) {
      _error =
          "This source is misconfigured: loadPage and loadNext cannot both be null"
              .tl;
      Future.microtask(() {
        if (mounted) setState(() {});
      });
      return;
    }
    if (_data[page] != null || _loading[page] == true) {
      return;
    }
    _loading[page] = true;
    try {
      if (widget.loadPage != null) {
        var res = await widget.loadPage!(page);
        if (!mounted) return;
        if (res.success) {
          if (res.data.isEmpty) {
            setState(() {
              _data[page] = const [];
              _maxPage ??= page;
            });
          } else {
            setState(() {
              _data[page] = res.data;
              if (res.subData != null && res.subData is int) {
                _maxPage = res.subData;
              }
            });
          }
        } else if (!silent) {
          setState(() {
            _error = friendlySourceError(res.errorMessage);
          });
        }
      } else {
        try {
          while (_data[page] == null) {
            await _fetchNext();
          }
          if (mounted) {
            setState(() {});
          }
        } catch (e) {
          if (mounted && !silent) {
            setState(() {
              _error = friendlyError(e);
            });
          }
        }
      }
    } catch (e) {
      // 源脚本 / 网络层抛异常（不是返回 Res.error）时，以前这里没有任何兜底：
      // _data[page] 一直是 null、_error 一直为 null，build 里再调 _loadPage
      // 又立刻抛一次 —— 界面就永久卡在骨架屏。这是断网进分类列表的实际表现。
      if (mounted && !silent) {
        setState(() {
          _error = friendlyError(e);
        });
      }
    } finally {
      _loading[page] = false;
      if (mounted) {
        storeState();
        // 只在「用户主动翻到的页」加载成功后预取，静默加载自己不再触发预取，
        // 否则会顺着 2、3、4… 一路把整本分类全下完。
        if (!silent && _error == null && _data[page] != null) {
          _prefetch(page + 1);
        }
      }
    }
  }

  Future<void> _fetchNext() async {
    var res = await widget.loadNext!(_nextUrl);
    _data[_data.length + 1] = res.data;
    if (res.subData == null) {
      _maxPage = _data.length;
    } else {
      _nextUrl = res.subData;
    }
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicListDisplayMode'];
    return type == 'paging' ? buildPagingMode() : buildContinuousMode();
  }

  Widget buildPagingMode() {
    final body = _buildPagingBody();
    // 只有一页时不留那条 54dp 的底栏。`_maxPage == null`（源不上报总页数）
    // 必须留：这种源只能靠「下一页」往后翻，把底栏藏了就没法翻页了。
    //
    // 错误态一并藏掉：主体此时整屏是重试提示，底栏还挂着「页面 1 / ?」和两颗
    // 箭头，点了只会再失败一次 —— 是死控件，还占了错误说明的垂直空间。
    if (!_showPageBar) {
      return body;
    }
    // 胶囊是 overlay，不再吃掉一整条底部布局高度：网格可以铺到屏幕底边，
    // 原先那片跟着胶囊出现的白色底板随之消失。
    final reduceMotion = kcReduceMotion(context);
    final fadeDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: Stack(
        children: [
          Positioned.fill(child: body),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              // 淡出后不挡住下面的封面：此时点击应该落到网格上，而不是被一层
              // 透明的胶囊吃掉。
              ignoring: _pageBarHidden,
              child: AnimatedOpacity(
                opacity: _pageBarHidden ? 0 : 1,
                duration: fadeDuration,
                curve: Curves.easeOut,
                child: AnimatedSlide(
                  // 往下沉一点再淡出，收得比纯改透明度更像「让开」。
                  offset: _pageBarHidden
                      ? const Offset(0, 0.35)
                      : Offset.zero,
                  duration: fadeDuration,
                  curve: Curves.easeOut,
                  child: _buildPageBar(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 分页条是否可见（body 末尾要按它预留等高滚动余量）。
  bool get _showPageBar => _maxPage != 1 && _error == null;

  Widget _buildPagingBody() {
    if (_error != null) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
                // 整页取数失败往往是网络整体中断，此时封面的失败标记也多半是
                // 同一段时间落下的。重试时一并放开所有失败封面，否则列表回来
                // 了、封面仍停在「首字 + 重试点」上，看起来像只修了一半。
                CoverBox.refreshAll();
              },
            ),
          ),
        ],
      );
    }
    if (_data[_page] == null) {
      _loadPage(_page);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(child: _ComicGridSkeleton()),
        ],
      );
    }
    // 分页模式同理：本页 0 条时别让用户对着白屏。分页胶囊由外层 Stack 负责，
    // 这里只替换主体，翻页箭头仍然可用。
    if (_data[_page]!.isEmpty && _error == null && _loading[_page] != true) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          Expanded(child: EmptyState(title: "No results".tl)),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: kcBrandAdaptive(context),
      child: SmoothCustomScrollView(
        // SmoothCustomScrollView 默认会在末尾再补一段 context.padding.bottom；
        // 悬浮胶囊的让位 [inset] 本身已经含了系统底部 padding，有胶囊时关掉
        // 自动让位，避免两段叠加把最后一行推得离胶囊太远。无胶囊时保留默认。
        bottomPadding: _showPageBar ? 0 : null,
        // 换页回到顶部。`enablePageStorage` 默认是 false，以前这里是 `null`，
        // key 不变 → 滚动位置被沿用，从上一页底部翻页会直接落在新页的半山腰，
        // 顶上前几部漫画被跳过。带上页码的 key 让滚动视图跟着页码重建。
        key: enablePageStorage
            ? PageStorageKey('scroll$_page')
            : ValueKey('scroll$_page'),
        controller: widget.controller,
        slivers: [
          if (widget.leadingSliver != null) widget.leadingSliver!,
          SliverGridComics(
            comics: _data[_page] ?? const [],
            menuBuilder: widget.menuBuilder,
            allFavorite: widget.allFavorite,
            showSourceOnCover: widget.showSourceOnCover,
            showBottomSourceDate: widget.showBottomSourceDate,
            badgeAsTopLeftSource: widget.badgeAsTopLeftSource,
            openLocalIfAvailable: widget.openLocalIfAvailable,
          ),
          if (widget.trailingSliver != null) widget.trailingSliver!,
          if (_showPageBar)
            // 胶囊悬浮后不再压缩视口，末尾补一段不少于胶囊占位的空白，最后
            // 一行仍能滚到胶囊上方完整露出，不会被永久压在胶囊底下。
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: _pageBarBottomInset() + kcPagerPillHeight + kcSpaceSm,
              ),
            ),
        ],
      ),
    );
  }

  Widget buildContinuousMode() {
    if (_error != null && _data.isEmpty) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          // 这里原本还挂着分页条，但连续模式渲染的是 `_data.values` 的拼接，
          // `_page` 完全不参与渲染 —— 两颗箭头点了没有任何反应，是死控件。
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
                // 整页取数失败往往是网络整体中断，此时封面的失败标记也多半是
                // 同一段时间落下的。重试时一并放开所有失败封面，否则列表回来
                // 了、封面仍停在「首字 + 重试点」上，看起来像只修了一半。
                CoverBox.refreshAll();
              },
            ),
          ),
        ],
      );
    }
    if (_data[1] == null) {
      _loadPage(1);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(child: _ComicGridSkeleton()),
        ],
      );
    }
    final allComics = _data.values.expand((element) => element).toList();
    // 源返回「0 条」时 `_data[page]` 是**空列表**（不是 null）：不满足上面的
    // 骨架分支，`_maxPage` 又被 `??= page` 定成 1，把底部的「加载中」也关掉，
    // 于是整页纯白 —— 用户以为卡死（分类列表点进冷门标签的实测表现）。
    // 这里补一个明确空态，并保留顶部筛选条，让用户能直接换条件重试。
    if (allComics.isEmpty &&
        _error == null &&
        !_loading.values.any((element) => element)) {
      return SmoothCustomScrollView(
        key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
        controller: widget.controller,
        slivers: [
          if (widget.leadingSliver != null) widget.leadingSliver!,
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(title: "No results".tl),
          ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: kcBrandAdaptive(context),
      child: SmoothCustomScrollView(
        key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
        controller: widget.controller,
        slivers: [
          if (widget.leadingSliver != null) widget.leadingSliver!,
          SliverGridComics(
            comics: _data.values.expand((element) => element).toList(),
            menuBuilder: widget.menuBuilder,
            allFavorite: widget.allFavorite,
            showSourceOnCover: widget.showSourceOnCover,
            showBottomSourceDate: widget.showBottomSourceDate,
            badgeAsTopLeftSource: widget.badgeAsTopLeftSource,
            openLocalIfAvailable: widget.openLocalIfAvailable,
            onLastItemBuild: () {
              if (_error == null &&
                  (_maxPage == null || _data.length < _maxPage!)) {
                _loadPage(_data.length + 1);
              }
            },
          ),
          if (_error != null)
            SliverToBoxAdapter(
              child: Column(
                children: [
                  Row(
                    children: [
                      KcIcon(Symbols.error_rounded, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_error!, maxLines: 3)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Button.outlined(
                      onPressed: () {
                        setState(() {
                          _error = null;
                        });
                      },
                      child: Text("Retry".tl),
                    ),
                  ),
                ],
              ).paddingHorizontal(16).paddingVertical(8),
            )
          else if (_maxPage == null || _data.length < _maxPage!)
            const SliverListLoadingIndicator(),
          if (widget.trailingSliver != null) widget.trailingSliver!,
        ],
      ),
    );
  }
}

/// 页码网格：一次点击直达目标页。
///
/// 相比「弹窗 + 键盘 + 输入 + 确认」，少两步、不弹键盘、也不遮住列表。90 页
/// 的分类一屏能看到四十多页，打开时自动滚到当前页上方一点。
class _PagePickerDialog extends StatefulWidget {
  const _PagePickerDialog({required this.current, required this.maxPage});

  final int current;

  final int maxPage;

  @override
  State<_PagePickerDialog> createState() => _PagePickerDialogState();
}

class _PagePickerDialogState extends State<_PagePickerDialog> {
  static const _columns = 6;
  static const _cellHeight = 44.0;
  static const _gap = 8.0;

  /// 与 [ContentDialog] 的正文左右内边距一致，格子才不会贴到弹窗边缘。
  static const _hPadding = 16.0;

  late final ScrollController _controller = ScrollController(
    initialScrollOffset: _initialOffset(),
  );

  /// 让当前页落在可视区偏上，而不是贴在最顶端或最底端。
  double _initialOffset() {
    final row = (widget.current - 1) ~/ _columns;
    final offset = row * (_cellHeight + _gap) - 88;
    return offset > 0 ? offset : 0;
  }

  /// 弹窗宽度由 `ContentDialog` 定成 `min(400, 屏宽 - 16)`，这里照着算，
  /// 让 6 列刚好铺满 —— 写死列宽会留下一大块右侧空白。
  double _gridWidth(BuildContext context) {
    final dialogWidth = math.min(400.0, context.width - 16);
    return dialogWidth - _hPadding * 2;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gridWidth = _gridWidth(context);
    final cellWidth = (gridWidth - (_columns - 1) * _gap) / _columns;
    return ContentDialog(
      // 纯标题的紧凑头部：省下的 34dp 全给页码网格（见 [_PagePickerDialog]）。
      title: "Jump to page".tl,
      showClose: false,
      content: SizedBox(
        // 固定宽度：ContentDialog 外面是 IntrinsicWidth，不给尺寸它会去问
        // Wrap 的固有宽度，而 Wrap 会回答「全部格子排一行」。
        width: gridWidth + _hPadding * 2,
        child: ConstrainedBox(
          // 高度刻意不取整行：底部露出半行格子，用户才知道下面还有页。
          // 取 320 时正好塞下 6 整行，看起来像「一共就 36 页」。
          constraints: const BoxConstraints(maxHeight: 292),
          child: Scrollbar(
            controller: _controller,
            child: SingleChildScrollView(
              controller: _controller,
              padding: const EdgeInsets.symmetric(
                horizontal: _hPadding,
                vertical: 4,
              ),
              child: Wrap(
                spacing: _gap,
                runSpacing: _gap,
                children: [
                  for (var page = 1; page <= widget.maxPage; page++)
                    _buildCell(context, page, cellWidth),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCell(BuildContext context, int page, double width) {
    final cs = Theme.of(context).colorScheme;
    final selected = page == widget.current;
    return SizedBox(
      width: width,
      height: _cellHeight,
      child: Material(
        color: selected ? kcAccentColor(context) : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(kcRadius8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).pop(page),
          child: Center(
            child: Text(
              "$page",
              style: TextStyle(
                fontSize: kcBody,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                // 红底前景一律 kcOnAccent（恒白）；onPrimary 在 AMOLED 下是黑。
                color: selected ? kcOnAccent(context) : cs.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A paginated sliver grid that loads comics incrementally.
///
/// Unlike [SliverGridComics] which takes a pre-loaded [List<Comic]], this widget
/// accepts a [pageLoader] callback and loads pages lazily as the user scrolls.
/// This avoids loading thousands of comics into memory on page open.
///
/// For [selectAll] support, the parent should load all comics separately
/// (one-time operation) and populate the [selections] map. The widget only
/// checks [selections] for currently visible items, so the map may contain
/// more entries than are displayed.
class PaginatedSliverGridComics extends StatefulWidget {
  const PaginatedSliverGridComics({
    super.key,
    required this.pageLoader,
    this.pageSize = 30,
    this.selections,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.onLoadedComicsChanged,
    this.allFavorite = false,
    this.emptySubtitle,
    this.badgeColorBuilder,
    this.showSourceOnCover = true,
    this.showBottomSourceDate = false,
    this.badgeAsTopLeftSource = false,
    this.openLocalIfAvailable = false,
  });

  /// Loads a page of comics starting at [offset].
  /// Return an empty list to signal no more pages.
  final Future<List<Comic>> Function(int offset, int limit) pageLoader;

  /// Number of comics to load per page.
  final int pageSize;

  /// Selection map. May contain more entries than currently loaded.
  /// Keys are checked by identity (Comic does not override == by default,
  /// but FavoriteItem and History do).
  final Map<Comic, bool>? selections;

  final String? Function(Comic)? badgeBuilder;

  /// 可选：返回 badge 自定义底色，用于按业务维度（如漫画源）区分颜色。
  final Color? Function(Comic)? badgeColorBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  /// Called whenever the loaded comics list changes (page loaded or refresh).
  /// The parent can use this to track loaded comics for invertSelection etc.
  final void Function(List<Comic> loadedComics)? onLoadedComicsChanged;

  /// When true, every comic is treated as favorited (network favorites folders).
  final bool allFavorite;

  /// Subtitle shown in the empty state.
  final String? emptySubtitle;

  /// When false, the brief-mode top-right metadata pill is hidden entirely.
  final bool showSourceOnCover;

  /// When true, the brief-mode shows source/date as a bottom pill above the
  /// history progress bar.
  final bool showBottomSourceDate;

  /// When true and [badgeBuilder] returns non-null, use that badge as the
  /// top-left source pill instead of the comic subtitle (author).
  final bool badgeAsTopLeftSource;

  /// When true, tap opens a locally-downloaded copy if available (offline).
  final bool openLocalIfAvailable;

  @override
  State<PaginatedSliverGridComics> createState() =>
      PaginatedSliverGridComicsState();
}

class PaginatedSliverGridComicsState extends State<PaginatedSliverGridComics>
    with AutoListenMixin {
  final List<Comic> _comics = [];
  final List<int> _heroIDs = [];
  final Map<String, bool> _favoriteStatus = {};
  final Map<String, History> _historyStatus = {};

  bool _isLoading = false;
  bool _hasMore = true;
  bool _initialized = false;
  Object? _error;

  /// 世代号：refresh() 自增作废在途的「加载更多」请求，见 [_loadNextPage]。
  int _refreshToken = 0;

  static int _nextHeroID = 0;

  @override
  void initState() {
    super.initState();
    // Watch favorites/history so a change made elsewhere — e.g. favoriting a
    // comic from its detail page and popping back — reloads this paginated grid
    // and refreshes the status badges. Previously the grid relied solely on its
    // parent page's listener, which could silently skip the refresh when the
    // grid's GlobalKey state was null (not yet mounted / just rebuilt).
    listen(HistoryManager(), _onFavoritesChanged);
    listen(LocalFavoritesManager(), _onFavoritesChanged);
    _loadNextPage();
  }

  void _onFavoritesChanged() {
    if (mounted) refresh();
  }

  Future<void> _loadNextPage({int? token}) async {
    final requestToken = token ?? _refreshToken;
    // `_error` has to gate re-entry too: when a page throws, `_isLoading` goes
    // back to false in `finally`, so without this check the footer slot below
    // would re-request the same failing page every single frame. That both
    // hammered the network and left the user staring at an endless spinner
    // with no way to retry. Recovery goes exclusively through `retry()`.
    if (_isLoading || !_hasMore || _error != null) return;
    _isLoading = true;
    if (_initialized) {
      setState(() {});
    }
    try {
      final newComics = await widget.pageLoader(
        _comics.length,
        widget.pageSize,
      );
      if (!mounted) return;
      // 刷新已经发生：这一页属于上一世代，直接丢弃（否则旧的第 2 页会被
      // 追加到新列表里，或把空列表填成「从中间开始」）。
      if (requestToken != _refreshToken) return;
      if (newComics.isEmpty) {
        _hasMore = false;
      } else {
        for (var comic in newComics) {
          if (isBlocked(comic) == null) {
            _comics.add(comic);
            _heroIDs.add(_nextHeroID++);
          }
        }
        _precomputeStatusForNew(newComics);
        widget.onLoadedComicsChanged?.call(List.unmodifiable(_comics));
      }
      _initialized = true;
    } catch (e) {
      _error = friendlyError(e);
    } finally {
      _isLoading = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _precomputeStatusForNew(List<Comic> newComics) {
    final showFavorite = appdata.settings['showFavoriteStatusOnTile'] == true;
    final showHistory = appdata.settings['showHistoryStatusOnTile'] == true;

    if (showFavorite) {
      for (var comic in newComics) {
        if (isBlocked(comic) == null) {
          _favoriteStatus[comic.id] =
              widget.allFavorite ||
              LocalFavoritesManager().isExist(
                comic.id,
                ComicType.fromKey(comic.sourceKey),
              );
        }
      }
    }

    if (showHistory) {
      final batch = HistoryManager().findBatch(newComics.map((c) => c.id));
      _historyStatus.addAll(batch);
    }
  }

  /// Clear a failed page state and try again. This is the only supported way
  /// out of an error, see the guard at the top of [_loadNextPage].
  void retry() {
    setState(() {
      _error = null;
    });
    _loadNextPage();
  }

  /// Reset and reload from page 1.
  Future<void> refresh() async {
    // 刷新与「加载更多」可能同时在跑：以前 refresh 先清空列表，再调
    // _loadNextPage()，而后者开头有 `if (_isLoading) return;` —— 在途请求
    // 存在时直接返回，列表被清空却不会重拉第一页；旧请求回来又把第 2 页
    // 塞进空列表，页面就变成「从第 31 条开始」。
    // 用世代号作废旧请求，并清掉 _isLoading 让本次重拉真正执行。
    final token = ++_refreshToken;
    _comics.clear();
    _heroIDs.clear();
    _favoriteStatus.clear();
    _historyStatus.clear();
    _hasMore = true;
    _initialized = false;
    _error = null;
    _isLoading = false;
    await _loadNextPage(token: token);
  }

  @override
  Widget build(BuildContext context) {
    // Initial loading state
    if (!_initialized && _isLoading) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: KcPageLoading(),
      );
    }

    // Error on first load
    if (_error != null && _comics.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KcIcon(Symbols.error_rounded, size: 48),
              const SizedBox(height: 8),
              Text(_error.toString()),
            ],
          ),
        ),
      );
    }

    // Empty state
    if (_comics.isEmpty && !_hasMore) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          title: 'No comics'.tl,
          subtitle:
              (widget.emptySubtitle ??
                      "No comics yet? Add a comic source or favorite some comics.")
                  .tl,
        ),
      );
    }

    // Main grid: childCount = comics + 1 (footer slot)
    final showFooter = _hasMore || _isLoading;

    return AnimatedBuilder(
      animation: appdata.settings,
      builder: (context, _) => _kcCenteredGridSliver(SliverGrid(
        delegate: SliverChildBuilderDelegate((context, index) {
          // Footer slot
          if (index == _comics.length) {
            // A failed page must be *visible*, otherwise the user only sees a
            // spinner where the rest of the list should have arrived.
            if (_error != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(kcSpaceLg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error.toString(), textAlign: TextAlign.center),
                      const SizedBox(height: kcSpaceSm),
                      Button.text(onPressed: retry, child: Text("Retry".tl)),
                    ],
                  ),
                ),
              );
            }
            if (showFooter) {
              if (!_isLoading) {
                // Trigger next page load
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _loadNextPage();
                });
              }
              // 分页「加载更多」曾经是这里唯一还在转圈的列表底部：同一个文件
              // 里 2157 行的另一条列表已经用 ListLoadingIndicator 爬小人了，
              // 两个网格滚到底看到的却是两套动画。
              return const ListLoadingIndicator();
            }
            return const SizedBox.shrink();
          }

          final comic = _comics[index];
          final badge = widget.badgeBuilder?.call(comic);
          final isSelected = widget.selections == null
              ? false
              : widget.selections![comic] ?? false;

          final tile = ComicTile(
            comic: comic,
            badge: badge,
            badgeColor: widget.badgeColorBuilder?.call(comic),
            menuOptions: widget.menuBuilder?.call(comic),
            onTap: widget.onTap != null
                ? () => widget.onTap!(comic, _heroIDs[index])
                : null,
            onLongPressed: widget.onLongPressed != null
                ? () => widget.onLongPressed!(comic, _heroIDs[index])
                : null,
            heroID: _heroIDs[index],
            isFavorite: _favoriteStatus[comic.id],
            history: _historyStatus[comic.id],
            showSourceOnCover: widget.showSourceOnCover,
            showBottomSourceDate: widget.showBottomSourceDate,
            badgeAsTopLeftSource: widget.badgeAsTopLeftSource,
            openLocalIfAvailable: widget.openLocalIfAvailable,
          );

          if (widget.selections == null) {
            return RepaintBoundary(child: tile);
          }
          return _SelectableComicCell(
            key: ValueKey(comic.id),
            selected: isSelected,
            child: tile,
          );
        }, childCount: _comics.length + (showFooter ? 1 : 0)),
        gridDelegate: SliverGridDelegateWithComics(
                textScale:
                    MediaQuery.textScalerOf(context).scale(kcBody) / kcBody,
              ),
      )),
    );
  }
}
