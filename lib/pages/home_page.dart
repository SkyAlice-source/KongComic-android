import 'dart:async';
import 'dart:math' as math;
import 'package:kong_comic/foundation/appdata.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/consts.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/pages/comic_details_page/comic_page.dart';
import 'package:kong_comic/pages/comic_source_page.dart';
import 'package:kong_comic/foundation/follow_updates.dart';
import 'package:kong_comic/pages/follow_updates_page.dart';
import 'package:kong_comic/pages/image_favorites_page/image_favorites_page.dart';
import 'package:kong_comic/pages/reader/reader.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/translations.dart';

import 'local_comics_page.dart';

/// 平板/宽屏下英雄卡（封面大卡）的最大宽度，避免随屏宽线性放大导致卡片过大。
/// 手机屏宽 * 0.60 恒定小于此值，故手机版外观不受此上限影响。
const double _maxHeroCardWidth = 420;

/// 整叠（装饰卡 + 层间缝 + 主卡）统一向下让位的距离。
/// 主卡顶边原来贴着 `Stack` 的 Clip.hardEdge，顶部那半圈接触阴影被直接
/// 裁平，看起来像被切了一刀。留出一个缝宽 + 2dp：缝在四边都能完整露出，
/// 阴影向上扩散的部分也落在裁切边界内。banner 内的富余是 12dp，够用。
const double _stackTopInset = kcStackSeamWidth + 2.0;

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with AutoListenMixin {
  final _currentComic = ValueNotifier<FavoriteItem?>(null);
  Key _bannerKey = UniqueKey();

  /// bento 模式下主卡下方内容（英雄信息 + 提示 + 仪表盘）的实测入口。
  /// 首屏能否收在 dock 上方取决于「banner 高 + 下方实测高 ≤ 内容区」，
  /// 用实测而非估算，覆盖大字号、长书名、页脚出现等所有高度变化来源。
  final GlobalKey _bentoBelowKey = GlobalKey();

  /// 为把下方内容收进首屏，已从主卡高度公式里扣掉的部分（≥0）。
  double _bentoShrink = 0;

  /// 追更宽卡是否正显示「有更新封面条」页脚。页脚出现时仪表盘比无更新时
  /// 高出固定的一段（封面条 36dp + kcSpaceMd 间距），主卡高度需要同步让位，
  /// 否则末行「漫画源」宽卡会被 dock 压住（真机实测：首屏只露半截）。
  bool _followFooterVisible = false;

  /// 由 _BentoDashboard 在追更数据刷新后上报；只在状态翻转时回调。
  void _onFollowFooterVisibleChanged(bool visible) {
    if (visible == _followFooterVisible) return;
    _followFooterVisible = visible;
    // 回调可能发生在子树 initState / 监听通知期间，推迟到帧末再重建，
    // 避免「setState() or markNeedsBuild() called during build」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  /// 帧末实测下方内容高度，必要时微调主卡高度（收敛后不再触发重建）。
  ///
  /// [bannerHeight] 是本帧实际使用的主卡高度；[maxShrink] 保证主卡不会被
  /// 压破 [minBannerHeight] 保底。溢出 >1dp 追加收缩；富余 >2dp 且有已收缩
  /// 量时逐步还回去（清空追更 / 删字体缩放回落时恢复大主卡）。
  void _scheduleBentoFit(
    double bannerHeight,
    double contentArea,
    double maxShrink,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final below = _bentoBelowKey.currentContext?.size?.height;
      if (below == null || below <= 0) return;
      final overflow = bannerHeight + below - contentArea;
      double? next;
      if (overflow > 1) {
        next = math.min(_bentoShrink + overflow, maxShrink);
      } else if (overflow < -2 && _bentoShrink > 0) {
        next = math.min(_bentoShrink + overflow, maxShrink);
      }
      if (next != null) {
        next = next.clamp(0.0, math.max(0.0, maxShrink));
        if ((next - _bentoShrink).abs() > 0.5) {
          setState(() => _bentoShrink = next!);
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    listen(appdata.settings, () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _currentComic.dispose();
    super.dispose();
  }

  Future<void> _onRefresh() async {
    setState(() {
      _bannerKey = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isBento =
        (appdata.settings['homeStyle'] as String? ?? 'bento') == 'bento';
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        // dock 浮层高度跟随自适应底栏（大字号下栏体会长高），写死 58dp
        // 会让末行被浮岛底栏压住；bottomBarHeight 已含系统手势区。
        final dockHeight = NaviPane.of(context).bottomBarHeight;
        // 中间卡片内在高度：主卡宽上限 sw*0.60、高 cardW*1.4。
        // 用 LayoutBuilder 的内容列宽，而不是 MediaQuery 的整屏宽：宽屏下
        // 内容列被限到 900dp 并居中，按整屏算装饰卡会错位 112dp 并被裁。
        final sw = constraints.maxWidth;
        // 可用内容区高度（减去顶部状态栏和底部 dock）。
        final contentArea = math.max(
          0.0,
          availableHeight - context.padding.top - dockHeight,
        );
        // 主卡占可用高度的 0.42（与经典模式同一比例）。此前 bento 用 0.37
        // 是因为仪表盘更高；仪表盘压成紧凑四宫格后省出的空间全部还给主卡，
        // 封面堆叠恢复大气。若只扣 contentArea，末行实际只升高约 13dp，
        // 这里直接从主卡高度里减，末行上方就稳定留出 bottomGap。
        // 底部滚动留白同样是 dock + bottomGap，两者对齐后首屏内容刚好收在
        // 胶囊上方，不依赖机型的内容高度差。
        final bottomGap = kcPageBottomGap + kcSpaceLg;
        // 保底 160dp：极矮屏/超大字号下扣完别把主卡压成一条线。
        // 顶部主卡（封面堆叠）保持原大小不缩——首屏空间从仪表盘省
        // （手机端 2×2 四宫格），实测收口只在极端情况下兜底。
        const minBannerHeight = 160.0;
        // 追更卡有更新时会出现封面条页脚（24dp + kcSpaceSm 间距），仪表盘
        // 整体比无更新时高这一段；主卡高度同步让位作首帧预估，最终以
        // _scheduleBentoFit 的实测为准。
        final followFooterReserve =
            isBento && _followFooterVisible ? kcSpaceSm + 24.0 : 0.0;
        // 主卡高度公式不含 _bentoShrink：由它单独决定收缩量上限，保证主卡
        // 不会被压破 minBannerHeight 保底。
        final baseBannerHeight =
            contentArea * 0.42 - bottomGap - followFooterReserve;
        final maxShrink = math.max(0.0, baseBannerHeight - minBannerHeight);
        final bannerHeight = math.max(
          minBannerHeight,
          baseBannerHeight - _bentoShrink,
        );
        final cardW = math.min(
          math.min(sw * 0.60, _maxHeroCardWidth),
          math.max(0.0, (bannerHeight - kcSpaceMd) / 1.4),
        );
        if (isBento) {
          // 帧末实测下方内容是否收得进首屏，必要时微调主卡高度。
          _scheduleBentoFit(bannerHeight, contentArea, maxShrink);
        }
        return _BannerProvider(
          bannerHeight: bannerHeight,
          child: RefreshIndicator(
            onRefresh: _onRefresh,
            child: SmoothCustomScrollView(
              // 首屏内容现在按「胶囊上方收尾」算，可能刚好一屏放得下；
              // 关掉可滚动会让下拉刷新一起失效（Bouncing 不产生 overscroll）。
              alwaysScrollable: true,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.only(top: context.padding.top),
                ),
                _Banner(
                  key: _bannerKey,
                  height: bannerHeight,
                  width: sw,
                  cardWidth: cardW,
                  fanTilt: false,
                  currentComicNotifier: _currentComic,
                ),
                if (isBento) ...[
                  // 三个组件原来是各自独立的 sliver；合并进一个实测容器后
                  // 首屏适配按整段真实高度算，而不是按比例猜。stretch 保持
                  // 原来的「sliver 子项占满内容列宽」行为。
                  SliverToBoxAdapter(
                    child: Column(
                      key: _bentoBelowKey,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _BentoHeroInfo(currentComicNotifier: _currentComic),
                        const _HomeHints(),
                        _BentoDashboard(
                          onFooterVisibleChanged: _onFollowFooterVisibleChanged,
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  _ComicInfoSection(currentComicNotifier: _currentComic),
                  // _HomeHints 现在返回普通 box（bento 分支由实测容器统一
                  // 包裹），经典模式这里补上 sliver 包裹。
                  SliverToBoxAdapter(child: _HomeHints()),
                  const _HomeCapsules(),
                  const _BottomModules(),
                ],
                SliverPadding(
                  padding: EdgeInsets.only(
                    bottom: dockHeight + kcPageBottomGap + kcSpaceLg,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    // 宽屏/平板：限制内容最大宽度并居中，避免单列在宽屏上拉满全屏、
    // 按钮/卡片被过度拉伸。手机宽度 < changePoint，分支不进入，外观与手机版一致。
    if (context.width > changePoint) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kcContentMaxWidth),
          child: content,
        ),
      );
    }
    return content;
  }
}

class _BannerProvider extends InheritedWidget {
  final double bannerHeight;
  const _BannerProvider({required this.bannerHeight, required super.child});
  @override
  bool updateShouldNotify(_BannerProvider old) =>
      old.bannerHeight != bannerHeight;
}

class _Banner extends StatefulWidget {
  final double height;

  /// 内容列的宽度（由主页 LayoutBuilder 传入），不是整屏宽。
  /// 装饰卡按它居中，才不会在 900dp 内容列里按整屏宽偏出去 112dp 并被裁。
  final double width;

  /// 由主页 LayoutBuilder 统一算好的主卡宽度（受 banner 高度上限约束）。
  /// _Banner 不再自己按屏宽算，避免父子两套 cardW 不一致导致溢出。
  final double cardWidth;
  final bool fanTilt;
  final ValueNotifier<FavoriteItem?> currentComicNotifier;
  const _Banner({
    super.key,
    this.height = 360,
    required this.width,
    required this.cardWidth,
    this.fanTilt = false,
    required this.currentComicNotifier,
  });
  @override
  State<_Banner> createState() => _BannerState();
}

class _BannerState extends State<_Banner> with AutoListenMixin {
  int _currentIndex = 0;
  double _fanDragOffset = 0;
  Timer? _timer;

  /// 手动滑动切换后暂停自动轮播
  bool _pauseAutoPlay = false;

  /// 已确认加载失败的封面（按漫画 id）。
  ///
  /// 轮播每 4 秒换一张，AnimatedSwitcher 会把整张卡重建一次、CoverBox 的
  /// State 也随之销毁；不在这里记一笔，断网时会看到它一遍遍「重新加载」，
  /// 永远等不到失败态，也就永远没有重试按钮。
  final Set<String> _failedCovers = {};
  List<FavoriteItem> _comics = [];

  /// 上次重载时「首页轮播」选中的收藏夹快照。
  ///
  /// `appdata.settings` 是一个大 Map 的 ChangeNotifier：改阅读方向、记阅读进度、
  /// 开关任意一个设置都会 notifyListeners。以前直接 `listen(settings, _loadComics)`，
  /// 于是「读完一章退回首页」会重新洗牌整排封面 —— 用户看到的是刚读过的那本
  /// 突然被换成了别的书。只有真正影响轮播的键变了才重载。
  List<String> _bannerFolders = const [];

  bool _sameFolders(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onSettingsChanged() {
    final folders = (appdata.settings['homeBannerFolders'] as List)
        .cast<String>()
        .toList();
    if (_sameFolders(folders, _bannerFolders)) return;
    _loadComics();
  }

  void _loadComics() {
    final allFolderNames = userFolderNames();
    final selectedFolders = appdata.settings['homeBannerFolders'] as List;
    _bannerFolders = selectedFolders.cast<String>().toList();
    final folders = selectedFolders.isEmpty
        ? allFolderNames
        : selectedFolders
              .cast<String>()
              .where((f) => allFolderNames.contains(f))
              .toList();
    final all = <FavoriteItem>[];
    for (final folder in folders) {
      all.addAll(LocalFavoritesManager().getFolderComics(folder));
    }
    all.shuffle();
    final comics = all.take(7).toList();
    // 洗牌后把「当前显示的那本」挪回当前下标：收藏夹内容变化（新收藏 / 删收藏）
    // 需要重载，但不该把用户正在看的那张封面换掉。
    final current = widget.currentComicNotifier.value;
    if (current != null && comics.length > 1) {
      final idx = comics.indexWhere((c) => c.id == current.id);
      if (idx >= 0) {
        final keep = comics.removeAt(idx);
        comics.insert(_currentIndex.clamp(0, comics.length), keep);
      }
    }
    if (mounted) {
      setState(() {
        _comics = comics;
        if (_currentIndex >= _comics.length) {
          _currentIndex = _comics.isEmpty ? 0 : _comics.length - 1;
        }
        widget.currentComicNotifier.value = _comics.isNotEmpty
            ? _comics[_currentIndex]
            : null;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // No PageController needed
    _loadComics();
    listen(LocalFavoritesManager(), _loadComics);
    listen(appdata.settings, _onSettingsChanged);
    _startTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 只把 AnimatedSwitcher 归零是不够的：Timer 照跑会变成每 4 秒**瞬切**
    // 一张封面，比原来的淡入更刺眼。减少动效时必须让轮播彻底停摆。
    // MediaQuery 变化会重新触发这里，用户运行中改设置也能立即生效。
    if (kcReduceMotion(context)) {
      _timer?.cancel();
      _timer = null;
    } else if (_timer == null && !_pauseAutoPlay) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    // 手动滑动切换后暂停自动轮播（下拉刷新重建页面后恢复）
    if (_pauseAutoPlay || AppAnimations.reduceMotion) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || _comics.length < 2) return;
      setState(() {
        _currentIndex = (_currentIndex + 1) % _comics.length;
        widget.currentComicNotifier.value = _comics[_currentIndex];
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _navigateToComic(FavoriteItem c) {
    context.to(
      () => ComicPage(
        id: c.id,
        // 按漫画 id 拼的稳定 Hero 标签：与主卡封面的 Hero 对齐，点进详情时
        // 封面直接飞过去，而不是硬切一页骨架屏。
        heroTag: 'coverHome_${c.id}',
        sourceKey: c.type.comicSource?.key ?? '',
        cover: c.coverPath,
        title: c.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_comics.isEmpty) return const SliverToBoxAdapter(child: SizedBox());
    if (_comics.length < 3) {
      // Show single card centered when fewer than 3 comics
      // 注：3 本以下才退回单卡。3~4 本仍走堆叠，由 _buildStackedCards
      // 去重后少画外侧装饰卡（绝不重复封面），左右拖拽换卡入口也保留。
      return SliverToBoxAdapter(
        child: SizedBox(
          height: widget.height,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              // 与堆叠分支同样的顶部让位：单卡时接触阴影的上半圈也不能被
              // Stack 的 hardEdge 裁平。
              Padding(
                padding: const EdgeInsets.only(top: _stackTopInset),
                child: GestureDetector(
                  onTap: () => _navigateToComic(_comics[_currentIndex]),
                  child: _buildSingleCard(
                    context,
                    _comics[_currentIndex],
                    width: widget.cardWidth,
                  ),
                ),
              ),
            ],
          ),
        ).paddingVertical(2).paddingBottom(8),
      );
    }

    final cardW = widget.cardWidth;
    if (widget.fanTilt) {
      return _buildFanBanner(context, cardW);
    }
    return SliverToBoxAdapter(
      child: SizedBox(
        height: widget.height,
        // 方案 B-lite：整叠左右各淡出 kcStackEdgeFade 宽度，替代原来被
        // Clip.hardEdge 直切出的那道竖直硬边；不碰堆叠几何，也不改变
        // 「卡片刚好铺满首屏」的宽度。
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0.0, kcStackEdgeFade, 1 - kcStackEdgeFade, 1.0],
          ).createShader(rect),
          child: Stack(
            // 保留原版的 4 层堆叠，但裁在 banner 边界内：溢出部分不再跨到
            // 标题区 / 底部入口上。cardW 已由 banner 高度反算，装饰卡缩放后
            // 更小，不会触发裁切，只有极端窄屏才会削掉最外侧一点边缘。
            clipBehavior: Clip.hardEdge,
            alignment: Alignment.topCenter,
            children: [
              // Decorative stacked cards (background)
              ..._buildStackedCards(context, cardW, widget.width),
              // Main card with in-place replacement (AnimatedSwitcher)
              // 整叠（装饰卡 + 缝 + 主卡）统一下移 [_stackTopInset]，主卡
              // 不再贴着 Stack 顶边，顶部的缝和接触阴影不会被 Clip.hardEdge
              // 切掉；四边缝宽因此完全一致。
              //
              // 层间缝以前是独立的一层，压在装饰卡上、垫在主卡下面。切卡时
              // 主卡走 ScaleTransition（从 0 放大）并淡出旧卡，那块缝留在原地
              // 不动，于是每滑一次都会从卡片背后露出一圈白色圆角底板（用户
              // 实拍「中间卡片一直有个白色的底」）。现在把缝和主卡放进同一个
              // switcher child：缝跟着卡片一起缩放、淡入淡出，牌面之外不再有
              // 任何残留。静态几何完全不变（外层整体上移一个缝宽，卡片仍在
              // 原来的 top）。
              Positioned(
                top: _stackTopInset - kcStackSeamWidth,
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) {
                    if (kcReduceMotion(context)) return;
                    setState(() {
                      _fanDragOffset = (_fanDragOffset + details.delta.dx)
                          .clamp(-100.0, 100.0);
                    });
                  },
                  onHorizontalDragCancel: () {
                    if (_fanDragOffset != 0) {
                      setState(() => _fanDragOffset = 0);
                    }
                  },
                  onHorizontalDragEnd: (details) {
                    final vx = details.velocity.pixelsPerSecond.dx;
                    final dx = _fanDragOffset;
                    if (vx > 80 || dx > 44) {
                      HapticFeedback.selectionClick();
                      final prev =
                          (_currentIndex - 1 + _comics.length) % _comics.length;
                      _pauseAutoPlay = true;
                      setState(() {
                        _fanDragOffset = 0;
                        _currentIndex = prev;
                        widget.currentComicNotifier.value =
                            _comics[_currentIndex];
                      });
                    } else if (vx < -80 || dx < -44) {
                      HapticFeedback.selectionClick();
                      final next = (_currentIndex + 1) % _comics.length;
                      _pauseAutoPlay = true;
                      setState(() {
                        _fanDragOffset = 0;
                        _currentIndex = next;
                        widget.currentComicNotifier.value =
                            _comics[_currentIndex];
                      });
                    } else if (_fanDragOffset != 0) {
                      setState(() => _fanDragOffset = 0);
                    }
                  },
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _fanDragOffset),
                    duration: _fanDragOffset != 0 || kcReduceMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: kcSpring,
                    builder: (context, tx, child) => Transform.translate(
                      offset: Offset(tx, 0),
                      child: Transform.rotate(
                        angle: (tx / 26.0) * math.pi / 180.0,
                        child: child,
                      ),
                    ),
                    child: AnimatedSwitcher(
                      duration: kcReduceMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            scale: Tween<double>(
                              begin: 0.94,
                              end: 1.0,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: SizedBox(
                        key: ValueKey(_currentIndex),
                        width: cardW + 2 * kcStackSeamWidth,
                        height: cardW * 1.4 + 2 * kcStackSeamWidth,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Container(
                                  decoration: _stackSeamDecoration(
                                    context,
                                    shadow: false,
                                    fadeBottom: true,
                                  ),
                                ),
                              ),
                            ),
                            Center(
                              child: GestureDetector(
                                onTap: () =>
                                    _navigateToComic(_comics[_currentIndex]),
                                child: _buildSingleCard(
                                  context,
                                  _comics[_currentIndex],
                                  width: cardW,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ).paddingVertical(2).paddingBottom(8),
    );
  }

  /// Clash 仪表盘模式同款 3 卡扇形微倾英雄堆叠（左右各 ±5°、缩放 0.84、
  /// 16dp 圆角 + 2.5dp 画布描边 + 柔和弥散阴影 + 中央卡底部 3px 细进度条）。
  Widget _buildFanBanner(BuildContext context, double cardW) {
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardH = cardW * 1.38;
    final sideOffset = cardW * 0.54;
    final prevIdx = (_currentIndex - 1 + _comics.length) % _comics.length;
    final nextIdx = (_currentIndex + 1) % _comics.length;

    void selectIndex(int idx) {
      _pauseAutoPlay = true;
      setState(() {
        _currentIndex = idx;
        widget.currentComicNotifier.value = _comics[_currentIndex];
      });
    }

    Widget fanCard(
      FavoriteItem comic, {
      required bool isCenter,
      double angleDeg = 0,
      double scale = 1.0,
      double offsetX = 0,
      required VoidCallback onTap,
    }) {
      final history = isCenter
          ? HistoryManager().find(comic.id, comic.type)
          : null;
      final maxPage = history?.maxPage ?? 0;
      final double? progress = (history != null && maxPage > 0)
          ? (history.page / maxPage).clamp(0.0, 1.0)
          : null;

      Widget card = Container(
        width: cardW,
        height: cardH,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius16),
          border: Border.all(color: canvas, width: 2.5),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          boxShadow: [
            BoxShadow(
              color: kcShadowInk.withValues(
                alpha: isDark ? 0.42 : (isCenter ? 0.16 : 0.10),
              ),
              blurRadius: isCenter ? 26 : 16,
              offset: Offset(0, isCenter ? 10 : 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(kcRadius16 - 2),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildCover(comic, decorative: !isCenter),
              if (!isCenter)
                ColoredBox(color: Colors.black.withValues(alpha: 0.12)),
              if (isCenter && progress != null && progress > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 3,
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.25),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress,
                      child: Container(color: kcAccentColor(context)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

      if (!isCenter) {
        card = Transform.translate(
          offset: Offset(offsetX, 4),
          child: Transform.rotate(
            angle: angleDeg * math.pi / 180,
            child: Transform.scale(scale: scale, child: card),
          ),
        );
      }

      return GestureDetector(onTap: onTap, child: card);
    }

    final dragNorm = (_fanDragOffset / 110.0).clamp(-1.0, 1.0);
    final reduceMotion = kcReduceMotion(context);

    return SliverToBoxAdapter(
      child: SizedBox(
        height: widget.height,
        child: GestureDetector(
          onHorizontalDragUpdate: (details) {
            if (reduceMotion) return;
            setState(() {
              _fanDragOffset = (_fanDragOffset + details.delta.dx).clamp(
                -110.0,
                110.0,
              );
            });
          },
          onHorizontalDragEnd: (details) {
            final vx = details.velocity.pixelsPerSecond.dx;
            final dx = _fanDragOffset;
            if (vx > 80 || dx > 48) {
              HapticFeedback.selectionClick();
              _fanDragOffset = 0;
              selectIndex(prevIdx);
            } else if (vx < -80 || dx < -48) {
              HapticFeedback.selectionClick();
              _fanDragOffset = 0;
              selectIndex(nextIdx);
            } else if (_fanDragOffset != 0) {
              setState(() => _fanDragOffset = 0);
            }
          },
          onHorizontalDragCancel: () {
            if (_fanDragOffset != 0) {
              setState(() => _fanDragOffset = 0);
            }
          },
          child: Stack(
            alignment: Alignment.center,
            children: [
              fanCard(
                _comics[prevIdx],
                isCenter: false,
                angleDeg: -5 + dragNorm * 2.5,
                scale: 0.84 + (dragNorm > 0 ? dragNorm * 0.06 : 0),
                offsetX: -sideOffset + _fanDragOffset * 0.25,
                onTap: () => selectIndex(prevIdx),
              ),
              fanCard(
                _comics[nextIdx],
                isCenter: false,
                angleDeg: 5 + dragNorm * 2.5,
                scale: 0.84 + (dragNorm < 0 ? -dragNorm * 0.06 : 0),
                offsetX: sideOffset + _fanDragOffset * 0.25,
                onTap: () => selectIndex(nextIdx),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: _fanDragOffset),
                duration: _fanDragOffset != 0 || reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: kcSpring,
                builder: (context, tx, child) => Transform.translate(
                  offset: Offset(tx, 0),
                  child: Transform.rotate(
                    angle: (tx / 22.0) * math.pi / 180.0,
                    child: child,
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.94,
                        end: 1.0,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_currentIndex),
                    child: fanCard(
                      _comics[_currentIndex],
                      isCenter: true,
                      onTap: () => _navigateToComic(_comics[_currentIndex]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ).paddingVertical(2).paddingBottom(kcSpaceXs),
    );
  }

  /// 主页英雄区最多 4 张堆叠装饰封面（v1.5.18 视觉）。
  /// 以当前主卡为中心向左右各两张；漫画不足 5 本时按由内到外的顺序少画
  /// 外侧的（3 本画 2 张、4 本画 3 张），只从主卡以外的漫画里取，绝不重复。
  /// `Transform.scale` 按**中心**等比缩小
  /// （不调平底边，用户明确要求保留原来的错落感）。重叠处由主卡盖住，
  /// 层间缝的下段渐变淡出负责消掉底边错开处的硬折角。
  /// 尺寸全部由 [cardW] 派生，cardW 由主页按 banner 高度反算，因此整叠不会
  /// 溢出到标题区；装饰卡不显示图标和重试按钮，但保留淡灰书名首字作为
  /// 封面加载中 / 失败时的占位（见 [_buildCover]），避免出现纯色空框。
  ///
  /// 边缘按方案 A 收口：与主卡一样只用 [kcCardRadius] 单层圆角，原来 3dp
  /// 白边换成 [kcHairlineColor] 发丝描边。旧版四层 blur6 阴影叠加后糊成
  /// 一团且被 ClipRRect 裁掉，浅色下还有一圈「贴纸白框」，这里不复刻。
  ///
  /// 分层由两件事共同承担：越靠外的装饰卡叠越厚的 surface / 黑色 scrim，
  /// 视觉上退到背景里；**每张卡**（含 4 张装饰卡和主卡）都带一圈四边等宽
  /// 的实体色层间缝，保证复杂封面下前后关系仍然可读，也让装饰卡底边不再
  /// 是一条被横切的硬直线。描边只留 0.8dp 发丝做轮廓，不负责分层。
  List<Widget> _buildStackedCards(
    BuildContext context,
    double cardW,
    double sw,
  ) {
    final items = <Widget>[];
    final cs = Theme.of(context).colorScheme;
    // 浅色叠 surface（往背景淡化），深色叠纯黑（往背景压暗），两条路都是
    // 「让外侧卡片退后」，不会在浅色下出现一圈发白的贴纸边。
    final scrimColor = cs.brightness == Brightness.dark
        ? Colors.black
        : cs.surface;
    // 整叠的视觉宽度恰好是 2 × cardW：最外侧 layer=±2 缩到 0.8 后，外缘落在
    // sw/2 ± (2 × overlap + 0.4 × cardW)。原版 overlap=0.30 × cardW 时该式
    // 化简为 sw/2 ± cardW —— 只有 cardW ≈ sw/2 才刚好铺满。现在 cardW 改由
    // banner 高度反算，矮屏 / 720p 会被压到约 0.35sw，左右就各空出十几 dp
    // 纯白，看起来就是「卡片没填满框」（实拍 141：720p 左右各空约 51dp）。
    //
    // 让间距自适应：cardW 够大时维持原版 0.30 × cardW；cardW 偏小时把最外侧
    // 两张往外推，使外缘重新贴到内容列两边。clamp 到 0.80 × cardW 是保证
    // layer=±1 与 ±2 始终重叠，不会为了贴边把整叠拆成几张孤立的卡。
    final overlap = math.min(
      math.max(cardW * 0.30, sw / 4 - cardW * 0.20),
      cardW * 0.80,
    );
    // 缝不再是主卡专属：4 张装饰卡各自也带一圈四边等宽的缝，底边同样
    // 有收口。共用一个 [BoxDecoration] 实例，颜色/圆角/阴影完全一致。
    final seam = kcStackSeamWidth;
    final seamDecoration = _stackSeamDecoration(context);
    // 原来直接按 (_currentIndex + layer) % len 取漫画：只有 3 本时 ±1 与
    // ±2 两两撞车、4 本时最外侧两张撞车，左右会出现对称的同款封面。这里
    // 改成从「主卡以外的漫画」里按内层→外层顺序取，凑不够 4 张就少画外侧
    // 的，绝不重复；主卡的左右拖拽换卡逻辑完全不受影响。
    // 绘制仍按 |layer| 从大到小（外层先画、内层后画压在上面），保持原有
    // 前后层次；同为内层时左侧先画、右侧后画（排序结果 [-2,2,-1,1]）。
    final otherIndices = <int>[
      for (var d = 1; d < _comics.length; d++)
        (_currentIndex + d) % _comics.length,
    ];
    final layerSlots = const [-1, 1, -2, 2];
    final slots = <MapEntry<int, int>>[];
    final slotCount = math.min(layerSlots.length, otherIndices.length);
    for (var i = 0; i < slotCount; i++) {
      slots.add(MapEntry(layerSlots[i], otherIndices[i]));
    }
    slots.sort((a, b) {
      final byDepth = b.key.abs().compareTo(a.key.abs());
      return byDepth != 0 ? byDepth : a.key.compareTo(b.key);
    });
    final dragNorm = (_fanDragOffset / 100.0).clamp(-1.0, 1.0);
    for (final slot in slots) {
      final layer = slot.key;
      final comic = _comics[slot.value];
      final scale = 1.0 - layer.abs() * 0.1;
      final topOff = _stackTopInset + layer.abs() * 3.5;
      final parallaxX = _fanDragOffset * (0.12 * (3 - layer.abs()));
      final pos = sw * 0.5 + layer * overlap - cardW * 0.5 + parallaxX;
      // 5 卡阶梯扇形微倾：内层 ±3.2°、外层 ±6.4°，拖拽时跟手联动。
      final tiltAngle = (layer * 3.2 + dragNorm * 2.0) * math.pi / 180.0;
      final scrimAlpha = layer.abs() == 1 ? 0.10 : 0.22;
      items.add(
        Positioned(
          left: pos - seam,
          top: topOff - seam,
          width: cardW + 2 * seam,
          child: Transform.rotate(
            angle: tiltAngle,
            child: Transform.scale(
              scale: scale,
              child: SizedBox(
                width: cardW + 2 * seam,
                height: cardW * 1.4 + 2 * seam,
                // Clip.none 只放行缝外侧那圈柔和阴影；子节点尺寸都精确，
                // 不会真的溢出到标题区。
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 每张装饰卡自己的层间缝：底边也有一圈背景色收口，
                    // 不再是贯穿左右的硬直线（实拍 321「底部好像切割了」）。
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(decoration: seamDecoration),
                      ),
                    ),
                    Positioned(
                      left: seam,
                      top: seam,
                      width: cardW,
                      height: cardW * 1.4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(kcCardRadius),
                        child: Container(
                          decoration: BoxDecoration(
                            // 外沿统一走全站发丝色（浅色中性灰、深色
                            // onSurface@0.38）；层间前后关系交给缝，描边
                            // 只负责把封面轮廓从缝里划出来。
                            border: Border.all(
                              color: kcHairlineColorFromScheme(cs),
                              width: kcHairline,
                            ),
                            borderRadius: BorderRadius.circular(kcCardRadius),
                          ),
                          child: SizedBox(
                            height: cardW * 1.4,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: _buildCover(comic, decorative: true),
                                ),
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: ColoredBox(
                                      color: scrimColor.withValues(
                                        alpha: scrimAlpha,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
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
    return items;
  }

  /// 层间缝的统一外观：随主题的背景色 + 一圈柔和暗晕。
  /// 主卡和 4 张装饰卡的颜色、圆角完全一致，保证「每张卡四边等边」。
  ///
  /// [shadow] 只给装饰卡开：装饰卡靠这圈暗晕把底边收口，不会又变成一条
  /// 横切硬线。主卡用的是 `shadow: false`——它的缝是纯实体色，浮起感交给
  /// [_buildSingleCard] 里跟随卡片圆角的阴影；如果缝自己也投一道带向下
  /// offset 的矩形影，三层阴影会在主卡底边叠成一条边界笔直、与圆角脱节
  /// 的深灰横带（实拍 330/333 用户指出的「底部阴影有问题」）。
  ///
  /// [fadeBottom] 只给主卡开：把缝的下 30% 从实体色渐变到透明。装饰卡按
  /// 中心等比缩小，底边比主卡高，实体缝的竖直硬边原本会在装饰卡结束处
  /// 突然断掉形成白色 L 形折角；淡出后下段不再有硬边，顶部/中段的分层
  /// 缝仍完整。渐变与纯色互斥，所以 [color] 此时置空。
  BoxDecoration _stackSeamDecoration(
    BuildContext context, {
    bool shadow = true,
    bool fadeBottom = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final seamColor = cs.surface.withValues(alpha: isDark ? 0.72 : 0.82);
    return BoxDecoration(
      color: fadeBottom ? null : seamColor,
      gradient: fadeBottom
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [seamColor, seamColor, seamColor.withValues(alpha: 0)],
              stops: const [0.0, 0.70, 1.0],
            )
          : null,
      borderRadius: BorderRadius.circular(kcCardRadius + kcStackSeamWidth),
      // 零 offset、零 spread、柔 blur：四边对称的一圈淡晕，任何一边都不会
      // 比另一边更重，也不会留下矩形硬芯。分层主要靠实体色缝，这圈晕只
      // 负责把装饰卡底边收口，所以强度压到几乎看不见。
      boxShadow: shadow
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.06),
                blurRadius: 6,
              ),
            ]
          : null,
    );
  }

  Widget _buildSingleCard(
    BuildContext context,
    FavoriteItem comic, {
    double? width,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sw = widget.width;
    final cardW = width ?? (sw * 0.60).clamp(0.0, _maxHeroCardWidth);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            boxShadow: [
              // 接触阴影：四边均匀的一圈窄暗晕，盖在身后的装饰卡上。
              // 不加 spreadRadius——1dp 硬芯会让卡片底边像贴了一条深灰
              // 直线；不加 offset，左右与上下才会同样柔和。
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.11),
                blurRadius: 5,
              ),
              // 抬升阴影：只留极轻的向下趋势，配合大 blur 让底边阴影
              // 顺着圆角渐隐，而不是形成一条贯穿卡片宽度的硬横带。
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.14 : 0.06),
                blurRadius: 12,
                offset: const Offset(0, 1),
              ),
            ],
            borderRadius: BorderRadius.circular(kcCardRadius),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(kcCardRadius),
            child: Container(
              // 3dp 白边 → 0.8dp 发丝描边：浅色不再是「贴纸白框」，深色
              // 也能看清卡片轮廓；与主卡、装饰卡共用一条边缘语言。
              decoration: BoxDecoration(
                border: Border.all(
                  color: kcHairlineColor(context),
                  width: kcHairline,
                ),
                borderRadius: BorderRadius.circular(kcCardRadius),
              ),
              child: SizedBox(
                width: cardW,
                height: cardW * 1.4,
                child: Hero(
                  tag: 'coverHome_${comic.id}',
                  child: _buildCover(comic),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCover(FavoriteItem comic, {bool decorative = false}) {
    // 走全 App 统一的封面加载链（自定义封面 > 本地漫画 > CacheManager 网络缓存），
    // 不再用裸 CachedNetworkImage：那是第二套 HTTP 缓存，和 App 自己的
    // CacheManager 互不复用 —— 收藏页刚下好的封面到了主页要重下一遍，
    // 断网时主页就是一片空白（其它页面反而有图，用户会以为是主页坏了）。
    //
    // 占位/失败态由 CoverBox 兜住：加载中显示「书名首字」，失败给重试。
    return CoverBox(
      image: comicCoverImageProvider(comic),
      // 堆叠卡只是背景装饰：关掉图标与重试按钮（否则一屏四五个「重试」比
      // 空白还吵），但**保留淡灰书名首字**。以前装饰卡把 label 也设为 null，
      // 封面还没加载出来或加载失败时 CoverPlaceholder 只剩一块纯色，看起来
      // 就像一个「没填满内容的空框」；首字随 0.8/0.9 缩放一起变小，不抢主卡。
      label: comic.name,
      showIcon: !decorative,
      retryable: !decorative,
      failed: _failedCovers.contains(comic.id),
      onFailed: () => _failedCovers.add(comic.id),
      initialFontSize: decorative ? 38 : 52,
      // 只有主卡显示真实百分比：装饰卡是背景，一屏叠着三四张，环里再跳
      // 数字会把视线从主卡拽走。
      showProgressPercent: !decorative,
    );
  }
}

class _ComicInfoSection extends StatefulWidget {
  final ValueNotifier<FavoriteItem?> currentComicNotifier;
  const _ComicInfoSection({required this.currentComicNotifier});
  @override
  State<_ComicInfoSection> createState() => _ComicInfoSectionState();
}

class _ComicInfoSectionState extends State<_ComicInfoSection>
    with AutoListenMixin {
  @override
  void initState() {
    super.initState();
    // 阅读器是 push 上来的路由，主页留在下面保持存活、不会因为返回而重建，
    // ValueListenableBuilder 也只跟当前漫画变化走。不订阅历史的话，读完一话
    // 退回主页，进度行仍停在进入主页时的快照（用户会以为进度没保存）。
    listen(HistoryManager(), _onHistoryChanged);
  }

  void _onHistoryChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FavoriteItem?>(
      valueListenable: widget.currentComicNotifier,
      builder: (context, comic, _) {
        if (comic == null) return const SliverToBoxAdapter(child: SizedBox());
        final cs = Theme.of(context).colorScheme;
        // 漫画名字号与卡片一起收进 kcTitleMain(20)，但高度不再写死：
        // 见下方 AnimatedSize 的说明。
        final history = HistoryManager().find(comic.id, comic.type);
        final progress = history != null
            ? "Chapter %s · %s chapters read".tl
                  .replaceFirst("%s", "${history.ep}")
                  .replaceFirst("%s", "${history.readEpisode.length}")
            : null;
        final updatedTime = comic.time.isNotEmpty
            ? comic.time.substring(0, 10)
            : null;
        return SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceSm,
              kcSpaceLg,
              kcSpaceSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 标题高度交给 Text 自己算：单行只占一行、两行才撑两行，
                // 系统大字号也不会被写死的 64*scale 裁掉。原先固定双行高度
                // 让短书名下方空一大截，是「标题太大」的另一半原因。
                // AnimatedSize 让切换漫画时（单行 ↔ 两行）平滑过渡，避免
                // 下方 CTA 与信息行「啪」地跳一下。
                AnimatedSize(
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      comic.name.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcTitleMain,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ),
                if (comic.author.isNotEmpty || comic.tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: kcSpaceXs),
                    child: Text(
                      comic.author.isNotEmpty ? comic.author : comic.tags.first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcBody,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (progress != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: kcSpaceXs),
                    child: Text(
                      progress,
                      style: TextStyle(fontSize: kcBody, color: cs.onSurface),
                    ),
                  ),
                // 这里原来用 `history.maxPage` 显示「共 @count 集」，但
                // History.maxPage 是**当前章节的总页数**（阅读器写入的
                // max_page），收藏项本身也没有章节数字段。结果是「第 2 话
                // 4 页」被显示成「共 4 集」，没读过时还会显示「共 ? 集」。
                // 改成表述其真实含义，并在拿不到页数时整行不显示。
                if (history?.maxPage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: kcSpaceXs),
                    child: Text(
                      "This chapter has @count pages".tlParams({
                        'count': "${history!.maxPage}",
                      }),
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (updatedTime != null)
                  Padding(
                    padding: const EdgeInsets.only(top: kcSpaceXs),
                    child: Text(
                      "Updated @time".tlParams({'time': updatedTime}),
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: kcSpaceMd),
                KcPrimaryCta(
                  expand: true,
                  label: "Read Now".tl,
                  onTap: () => context.to(
                    () => ComicPage(
                      id: comic.id,
                      sourceKey: comic.type.comicSource?.key ?? '',
                      cover: comic.coverPath,
                      title: comic.name,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HomeCapsules extends StatefulWidget {
  const _HomeCapsules();
  @override
  State<_HomeCapsules> createState() => _HomeCapsulesState();
}

class _HomeCapsulesState extends State<_HomeCapsules> with AutoListenMixin {
  int _updateCount = 0;
  List<String> get folders => getEffectiveFollowFolders();
  void _refresh() {
    if (!mounted) return;
    setState(() {
      _updateCount = folders.fold(
        0,
        (sum, f) => sum + LocalFavoritesManager().countUpdates(f),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _refresh();
    listen(LocalFavoritesManager(), _refresh);
    listen(LocalManager(), _refresh);
    // 红点数量取决于「追更文件夹」设置（getEffectiveFollowFolders），
    // 用户改完设置回到主页时也要立即重算，否则要等下一次收藏变动。
    listen(appdata.settings, _refresh);
  }

  @override
  Widget build(BuildContext context) {
    final lc = LocalManager().count;
    return SliverToBoxAdapter(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kcSpaceLg,
              vertical: kcSpaceXs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _FlatBox(
                    icon: KcIcon(Symbols.refresh_rounded, size: 20),
                    label: "Follow Updates".tl,
                    value: _updateCount > 0 ? "$_updateCount" : null,
                    alert: _updateCount > 0,
                    onTap: () => context.to(() => const FollowUpdatesPage()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FlatBox(
                    icon: KcIcon(Symbols.folder_rounded, size: 20),
                    label: "Local".tl,
                    value: "$lc",
                    onTap: () => context.to(() => const LocalComicsPage()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomModules extends StatefulWidget {
  const _BottomModules();
  @override
  State<_BottomModules> createState() => _BottomModulesState();
}

class _BottomModulesState extends State<_BottomModules> with AutoListenMixin {
  @override
  void initState() {
    super.initState();
    // 主页是根 tab 里长期存活的页面：在「漫画源」页新增/删除源、或清空
    // 图片收藏后切回来，StatelessWidget 不会重建，这两个数字会一直停在
    // 上次进入主页时的快照。两个管理器都是 ChangeNotifier，订阅即可。
    listen(ComicSourceManager(), _onChanged);
    listen(ImageFavoriteManager(), _onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cc = ComicSource.all().length;
    final imgCount = ImageFavoriteManager().length;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: kcSpaceLg,
          vertical: kcSpaceXs,
        ),
        child: Row(
          children: [
            Expanded(
              child: _FlatBox(
                icon: KcIcon(Symbols.image_rounded, size: 20),
                label: "Image Favorites".tl,
                value: imgCount > 0 ? "$imgCount" : null,
                onTap: () => context.to(() => const ImageFavoritesPage()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FlatBox(
                icon: KcIcon(Symbols.language_rounded, size: 20),
                label: "Comic Source".tl,
                value: "$cc",
                onTap: () => context.to(() => const ComicSourcePage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlatBox extends StatelessWidget {
  final Widget icon;
  final String label;
  final String? value;
  final VoidCallback? onTap;
  final bool alert;
  const _FlatBox({
    required this.icon,
    required this.label,
    this.value,
    this.onTap,
    this.alert = false,
  });
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final minH =
        kcMinTapTarget *
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.6);
    return KcPressScale(
      pressedScale: 0.97,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius16),
          boxShadow: kcClashCardShadow(context),
        ),
        child: Material(
          color: kcTonalCard(context),
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(minHeight: minH),
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
              child: Row(
                children: [
                  IconTheme(
                    data: IconThemeData(
                      color: alert
                          ? kcBrandAdaptive(context)
                          : cs.onSurfaceVariant,
                      size: 20,
                    ),
                    child: icon,
                  ),
                  const SizedBox(width: kcSpaceSm),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcBody,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  if (value != null) ...[
                    const SizedBox(width: kcSpaceXs),
                    alert
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: kcSpaceSm,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: kcAccentColor(context),
                              borderRadius: BorderRadius.circular(kcPillRadius),
                            ),
                            child: Text(
                              value!,
                              style: TextStyle(
                                fontSize: kcCaption,
                                fontWeight: FontWeight.w600,
                                color: kcOnAccent(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          )
                        : Text(
                            value!,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 轻量主页底部提示区 —— 根据当前状态显示上下文引导文字。
/// 纯展示（SliverToBoxAdapter），不触碰任何现有组件逻辑/状态。
class _HomeHints extends StatefulWidget {
  const _HomeHints();

  @override
  State<_HomeHints> createState() => _HomeHintsState();
}

class _HomeHintsState extends State<_HomeHints> with AutoListenMixin {
  int _localCount = 0;
  int _favoriteCount = 0;
  int _sourceCount = 0;

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _localCount = LocalManager().count;
      _favoriteCount = LocalFavoritesManager().totalComics;
      _sourceCount = ComicSource.enabled().length;
    });
  }

  @override
  void initState() {
    super.initState();
    _localCount = LocalManager().count;
    _favoriteCount = LocalFavoritesManager().totalComics;
    _sourceCount = ComicSource.enabled().length;
    listen(LocalManager(), _refresh);
    listen(LocalFavoritesManager(), _refresh);
    listen(ComicSourceManager(), _refresh);
  }

  @override
  Widget build(BuildContext context) {
    // 只要任意一类内容存在，就不显示引导提示
    if (_sourceCount > 0 || _localCount > 0 || _favoriteCount > 0) {
      return const SizedBox.shrink();
    }

    final shown = <String>[
      'Go to "Comic Source" to add sources and discover more.'.tl,
      'No local comics yet? Tap "Local" above to add a comic folder.'.tl,
    ].take(2).toList();

    // 普通 box（原 SliverToBoxAdapter 已上移到主页的实测容器统一包裹）。
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: kcSpaceLg,
        vertical: 20,
      ),
      child: Column(
        children: shown.map((hint) => _HintCard(text: hint)).toList(),
      ),
    );
  }
}

class _HintCard extends StatelessWidget {
  final String text;
  const _HintCard({required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg, vertical: 14),
      decoration: BoxDecoration(
        color: kcTonalCard(context),
        borderRadius: BorderRadius.circular(kcRadius22),
        boxShadow: kcClashCardShadow(context),
      ),
      child: Row(
        children: [
          KcIcon(
            Symbols.lightbulb_rounded,
            size: 20,
            color: kcBrandAdaptive(context).withValues(alpha: 0.8),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: kcBody,
                color: cs.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
// Clash 仪表盘风主页组件（对照 unified_4screens.png 01 主页）
// 原版经典主页完整保留，可在「设置 → 外观 → 主页样式」随时切回。
// ════════════════════════════════════════════════════════════════════

/// 居中英雄信息区：书名 + 副标题 + 实心品牌红「继续阅读」胶囊 + 纯白「详情」胶囊。
class _BentoHeroInfo extends StatefulWidget {
  final ValueNotifier<FavoriteItem?> currentComicNotifier;
  const _BentoHeroInfo({required this.currentComicNotifier});

  @override
  State<_BentoHeroInfo> createState() => _BentoHeroInfoState();
}

class _BentoHeroInfoState extends State<_BentoHeroInfo> with AutoListenMixin {
  @override
  void initState() {
    super.initState();
    listen(HistoryManager(), () {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FavoriteItem?>(
      valueListenable: widget.currentComicNotifier,
      builder: (context, comic, _) {
        // 返回普通 box（外层由主页统一包进实测容器），不再自带 sliver。
        if (comic == null) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final history = HistoryManager().find(comic.id, comic.type);
        final subParts = <String>[];
        if (comic.author.isNotEmpty) {
          subParts.add(comic.author);
        } else if (comic.type.comicSource?.name != null) {
          subParts.add(comic.type.comicSource!.name);
        }
        if (history != null) {
          final maxPage = history.maxPage ?? 0;
          if (maxPage > 0) {
            final pct = ((history.page / maxPage) * 100).clamp(0, 100).round();
            subParts.add(
              "Ep @ep·@progress%".tlParams({'ep': history.ep, 'progress': pct}),
            );
          } else {
            subParts.add("Ep @ep".tlParams({'ep': history.ep}));
          }
        }
        final sourceKey = comic.type.comicSource?.key ?? '';
        // 已读到最后一页（100%）时不再说「继续阅读」：改「已读完」+ 重读图标。
        final finished =
            history != null &&
            (history.maxPage ?? 0) > 0 &&
            history.page >= (history.maxPage ?? 0);

        void openDetail() {
          context.to(
            () => ComicPage(
              id: comic.id,
              sourceKey: sourceKey,
              cover: comic.coverPath,
              title: comic.name,
            ),
          );
        }

        void openRead() {
          if (sourceKey.isEmpty) {
            openDetail();
            return;
          }
          context.to(
            () => ReaderWithLoading(id: comic.id, sourceKey: sourceKey),
          );
        }

        // 普通 box（原 SliverToBoxAdapter 已上移到主页的实测容器统一包裹）。
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            kcSpaceLg,
            kcSpaceSm,
            kcSpaceLg,
            kcSpaceSm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 轮播书名允许最多三行：长书名（含汉化组 / 副标题）不再
                // 在第一行硬截出「…」；短书名仍只占一行，高度随内容自适应。
                Text(
                  comic.name.displayTitle,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                if (subParts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subParts.join(' · '),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Builder(
                  builder: (context) {
                    // 首页英雄区两颗胶囊并排、都在首屏里抢空间：比全站主 CTA
                    // 的 48dp 收一档到 40dp，图标与内边距随之缩小，仍是舒适
                    // 的触控高度。
                    const heroCtaHeight = 40.0;
                    Widget secondaryPill({
                      IconData? icon,
                      Color? iconColor,
                      required String label,
                      required VoidCallback onTap,
                    }) {
                      final cs = Theme.of(context).colorScheme;
                      return Material(
                        color: cs.surfaceContainerLow,
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: kcTonalBorder(context),
                            width: kcHairline,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onTap,
                          child: Container(
                            // 与旁边的胶囊同高，并排才齐平。
                            height: heroCtaHeight,
                            padding: const EdgeInsets.symmetric(
                              horizontal: kcSpaceMd,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (icon != null) ...[
                                  KcIcon(
                                    icon,
                                    size: 16,
                                    filled: true,
                                    color: iconColor ?? cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: kcSpaceSm),
                                ],
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: kcBody,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }

                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (finished) ...[
                          // 已看完是「状态」不是「动作」：不再占用全站最醒目
                          // 的红色主 CTA（红胶囊 + 重读图标像在催你再读一遍），
                          // 降级为中性状态胶囊 + 绿色对勾（与漫画源卡的 okDot
                          // 状态绿同源）。点击仍是重读，语义降噪、外形不吵。
                          secondaryPill(
                            icon: Symbols.check_circle_rounded,
                            iconColor: kcStatusColor(context, ok: true),
                            label: "Completed".tl,
                            onTap: openRead,
                          ),
                        ] else ...[
                          // 主 CTA 统一用 KcPrimaryCta（朱砂胶囊），不再自绘黑底胶囊。
                          KcPrimaryCta(
                            label: history != null
                                ? "Continue Reading".tl
                                : "Read Now".tl,
                            icon: Symbols.play_arrow_rounded,
                            height: heroCtaHeight,
                            onTap: openRead,
                          ),
                        ],
                        const SizedBox(width: kcSpaceSm),
                        secondaryPill(label: "Details".tl, onTap: openDetail),
                      ],
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 2×2 Clash 风格 22dp 纯白圆角仪表盘卡片：左上图标块 + 右上等宽大数字 + 标题/状态副标题。
class _BentoDashboard extends StatefulWidget {
  const _BentoDashboard({this.onFooterVisibleChanged});

  /// 追更封面条页脚的出现/消失会上报给主页，让主卡高度同步让位。
  /// 页脚高度是固定 dp（封面条 36 + kcSpaceMd 间距），主页据此精确扣减。
  final ValueChanged<bool>? onFooterVisibleChanged;

  @override
  State<_BentoDashboard> createState() => _BentoDashboardState();
}

class _BentoDashboardState extends State<_BentoDashboard> with AutoListenMixin {
  int _updateCount = 0;

  /// 有更新的漫画封面（取前几张），填进「追更」宽卡的页脚。
  List<ImageProvider?> _updateCovers = const [];

  void _refresh() {
    if (!mounted) return;
    var count = 0;
    final covers = <ImageProvider?>[];
    for (final f in getEffectiveFollowFolders()) {
      count += LocalFavoritesManager().countUpdates(f);
      if (covers.length < 5) {
        for (final item in LocalFavoritesManager().getUpdates(f)) {
          if (covers.length >= 5) break;
          final p = comicCoverImageProvider(item);
          if (p != null) covers.add(p);
        }
      }
    }
    setState(() {
      _updateCount = count;
      _updateCovers = covers;
    });
    // 页脚出现/消失会改变首屏仪表盘高度，通知主页让主卡同步让位。
    // 回调内部自行去重并推迟 setState，重复调用无副作用。
    widget.onFooterVisibleChanged?.call(covers.isNotEmpty);
  }

  @override
  void initState() {
    super.initState();
    _refresh();
    listen(LocalFavoritesManager(), _refresh);
    listen(LocalManager(), _refresh);
    listen(ComicSourceManager(), _refresh);
    listen(ImageFavoriteManager(), _refresh);
    listen(appdata.settings, _refresh);
  }

  @override
  Widget build(BuildContext context) {
    final lc = LocalManager().count;
    final imgCount = ImageFavoriteManager().length;
    final enabledList = ComicSource.enabled();
    final enabledSources = enabledList.length;
    final totalSources = ComicSource.all().length;
    final recentLocal = LocalManager().getRecent().take(3).toList();

    Widget buildMiniCovers(
      List<ImageProvider?> providers, {
      double w = 18,
      double h = 24,
    }) {
      if (providers.isEmpty) return const SizedBox.shrink();
      final cs = Theme.of(context).colorScheme;
      final step = w - 6;
      return SizedBox(
        height: h,
        width: (providers.length - 1) * step + w,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < providers.length; i++)
              Positioned(
                left: i * step,
                child: Container(
                  width: w,
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kcRadius4),
                    border: Border.all(
                      color: cs.surfaceContainerLow,
                      width: 1.4,
                    ),
                    color: kcTonalChip(context),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: providers[i] == null
                      ? null
                      : Image(
                          image: providers[i]!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                ),
              ),
          ],
        ),
      );
    }

    final followCard = _ClashBentoCard(
      icon: Symbols.refresh_rounded,
      metric: "$_updateCount",
      title: "Follow Updates".tl,
      subtitle: _updateCount > 0 ? "Has new updates".tl : "Up to date".tl,
      accent: _updateCount > 0,
      // 末行放有更新的封面条：此前「追更」卡下半截是空的，「本地」却有
      // 缩略图，同尺寸卡片一空一满显得像没做完。没有更新时整行不占位。
      // 尺寸与「本地」卡的缩略图一致（18×24），同行两卡才等高。
      footer: _updateCovers.isNotEmpty
          ? buildMiniCovers(_updateCovers)
          : null,
      onTap: () => context.to(() => const FollowUpdatesPage()),
    );
    final localCard = _ClashBentoCard(
      icon: Symbols.folder_rounded,
      metric: "$lc",
      title: "Local".tl,
      subtitle: lc > 0 ? "Local Comics".tl : "CBZ / ZIP",
      footer: recentLocal.isNotEmpty
          ? buildMiniCovers(
              recentLocal.map((c) => comicCoverImageProvider(c)).toList(),
            )
          : null,
      onTap: () => context.to(() => const LocalComicsPage()),
    );
    final imageCard = _ClashBentoCard(
      icon: Symbols.image_rounded,
      metric: "$imgCount",
      title: "Image Favorites".tl,
      subtitle: "Saved pages".tl,
      onTap: () => context.to(() => const ImageFavoritesPage()),
    );
    final sourceCard = _ClashBentoCard(
      icon: Symbols.language_rounded,
      metric: "$totalSources",
      title: "Comic Source".tl,
      subtitle: enabledSources > 0
          ? (enabledList.isNotEmpty
                ? enabledList.first.name +
                      (enabledList.length > 1
                          ? " +${enabledList.length - 1}"
                          : "")
                : "@c enabled".tlParams({'c': enabledSources}))
          : "Not configured".tl,
      okDot: enabledSources > 0,
      onTap: () => context.to(() => const ComicSourcePage()),
    );

    // 普通 box（原 SliverToBoxAdapter 已上移到主页的实测容器统一包裹）。
    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceXs, kcSpaceLg, 8),
      child: LayoutBuilder(
          builder: (context, constraints) {
            // 平板/宽屏（≥ 600dp）保持 1×4 横排一行。手机端用 2×2 四宫格
            // （追更+本地 / 图片收藏+漫画源，等分等高）：主卡（封面堆叠）
            // 保持原大小不缩，首屏空间从仪表盘省出来，四张卡 + 英雄信息
            // 才能一起收在 dock 上方。
            if (constraints.maxWidth >= kcGridCompactBreakpoint) {
              final cards = [followCard, localCard, imageCard, sourceCard];
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 11),
                      Expanded(child: cards[i]),
                    ],
                  ],
                ),
              );
            }
            return Column(
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: followCard),
                      const SizedBox(width: 11),
                      Expanded(child: localCard),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: imageCard),
                      const SizedBox(width: 11),
                      Expanded(child: sourceCard),
                    ],
                  ),
                ),
              ],
            );
          },
      ),
    );
  }
}

class _ClashBentoCard extends StatelessWidget {
  const _ClashBentoCard({
    required this.icon,
    required this.metric,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.footer,
    this.accent = false,
    this.okDot = false,
  });

  final IconData icon;
  final String metric;
  final String title;
  final String subtitle;
  final Widget? footer;
  final VoidCallback onTap;
  final bool accent;
  final bool okDot;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final tint = accent ? kcBrandAdaptive(context) : cs.onSurfaceVariant;
    final iconWidget = KcIcon(icon, size: 20, color: tint, filled: accent);
    final metricWidget = KcRollingMetric(
      value: metric,
      style: TextStyle(
        fontSize: kcTitleMain,
        fontWeight: FontWeight.w600,
        color: accent ? kcBrandAdaptive(context) : cs.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final titleWidget = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: kcBody,
        fontWeight: FontWeight.w600,
        color: cs.onSurface,
      ),
    );
    Widget subtitleRow() => Row(
      children: [
        if (okDot) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: kcStatusColor(context, ok: true),
            ),
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: kcCaption, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );

    // 仪表盘卡统一「图标 ↖ / 数字 ↗ / 标题 / 副标题」版式（可选末行缩略图
    // 封面条）。紧凑规格：上下 padding kcSpaceSm(8)、图标行到标题 kcSpaceSm
    // —— 2×2 四宫格把首屏高度优先让给顶部封面主卡（0.42 比例），卡片在
    // 信息完整的前提下尽量矮。
    final content = ConstrainedBox(
      // 同行两张卡「本地」带缩略图、另一张没有：统一最小高度，避免行高
      // 随内容跳变。
      constraints: const BoxConstraints(minHeight: 120),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceSm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [iconWidget, const Spacer(), metricWidget]),
            const SizedBox(height: kcSpaceSm),
            titleWidget,
            const SizedBox(height: 2),
            subtitleRow(),
            if (footer != null) ...[
              const SizedBox(height: kcSpaceSm),
              footer!,
            ],
          ],
        ),
      ),
    );
    return KcPressScale(
      pressedScale: 0.97,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius22),
          boxShadow: kcClashCardShadow(context),
        ),
        child: Material(
          color: kcTonalCard(context),
          // 深色 / AMOLED 下无弥散投影，补一条 0.8dp 极细发丝描边，让纯黑底上的
          // 卡片边缘依然清晰利落，不融进背景。
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kcRadius22),
            side: isDark
                ? BorderSide(color: kcTonalBorder(context), width: kcHairline)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: content),
        ),
      ),
    );
  }
}
