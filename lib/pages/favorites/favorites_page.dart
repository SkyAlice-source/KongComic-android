import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/components/scroll_top_fab.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/bookshelf_layout.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/foundation/res.dart';
import 'package:kong_comic/network/download.dart';
import 'package:kong_comic/network/cache.dart';
import 'package:kong_comic/pages/comic_details_page/comic_page.dart';
import 'package:kong_comic/pages/explore_page.dart';
import 'package:kong_comic/pages/reader/reader.dart';
import 'package:kong_comic/components/quick_search.dart';
import 'package:kong_comic/pages/settings/settings_page.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:kong_comic/pages/favorites/recommend_basis.dart';

part 'favorite_actions.dart';
part 'side_bar.dart';
part 'local_favorites_page.dart';
part 'network_favorites_page.dart';

/// 收藏页：顶栏（标题 / leading / 工具）已全部并入 NaviPane 共享顶栏，
/// 各文件夹视图通过 [pushTopBar] 注入各自的顶栏内容。
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> with AutoListenMixin {
  String? folder;

  bool isNetwork = false;

  FolderList? folderList;

  // 收藏页整体回顶按钮：上滑露出，静止后由 AutoHideValueNotifier 自动收起，
  // 避免常驻右下角压住列表项的三点菜单。
  final ScrollController _scrollController = ScrollController();
  final AutoHideValueNotifier _showFab = AutoHideValueNotifier(false);
  double _scrollPos = 0;

  /// 收藏变化：让模块级推荐依据缓存下次重算（发现页也会用到同一份依据）。
  void _onFavoritesChanged() {
    invalidateRecommendBasis();
    // 回调可能来自 dispose 之后的异步路径。
    if (mounted) setState(() {});
  }

  /// 顶栏注入签名（本页各视图共用一个写入器；同一时刻只有一个视图前台）。
  String? _topBarSig;

  /// 本页在 NaviPane 底栏里的索引（首次 build 时记录）。语义与历史页
  /// _syncTopBar 相同：不在前台时清签名，切回来能重新注入。
  int? _myPageIndex;

  /// 上一次真正写进顶栏的组件实例。
  ///
  /// 只靠 [sig] 早退是不够的：换 tab 时 [NaviPane.updatePage] 会把三个
  /// notifier 重置为 null，而本页若没被销毁（LaidBack 保活），签名字段仍在、
  /// 切回来时 `_topBarSig == sig` 直接 return —— 顶栏操作就永久补不回来，
  /// 表现为「更多菜单没了 / 点了没反应」。所以除签名外还要确认顶栏里此刻
  /// 放的仍是我们上次写入的那几个实例。
  Widget? _injectedLeading;
  Widget? _injectedTitle;
  List<Widget>? _injectedActions;
  bool _injectedHideGlobal = false;

  /// NaviPane 当前页索引通知（本页据此在「切回前台」时补注入顶栏）。
  NaviPaneState? _pane;
  ValueNotifier<int>? _paneIndex;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pane = NaviPane.of(context);
    if (!identical(_pane, pane)) {
      _paneIndex?.removeListener(_onPaneIndexChanged);
      _pane = pane;
      _paneIndex = pane.pageIndexListenable;
      _paneIndex!.addListener(_onPaneIndexChanged);
    }
  }

  /// 换 tab 时 [NaviPaneState.updatePage] 会清空顶栏 notifier，而本页实例
  /// 没被销毁；由于根 Tab 的页面 widget 是同一个 const 实例，框架会跳过
  /// 重建，[build] 不跑 → [pushTopBar] 没机会补回，顶栏工具胶囊/⋮ 就永久
  /// 消失。这里监听页索引，在被切回前台时强制重建一次，由 [pushTopBar]
  /// 的「顶栏里是否仍是上次写入的实例」校验触发重新注入。
  void _onPaneIndexChanged() {
    if (!mounted || _pane == null) return;
    if (_pane!.currentPage != _myPageIndex) return;
    setState(() {});
  }

  /// 把本视图的顶栏 leading / 标题 / 操作同步进 NaviPane 共享顶栏。
  ///
  /// 写值机制与历史页 _syncTopBar 相同：不能在 build 期直接写 notifier
  /// （「build 期间 setState」会被框架丢弃），必须 post-frame；sig 由调用方
  /// 构造（含影响顶栏内容的全部因素），防重复注入。
  void pushTopBar({
    required String sig,
    Widget? leading,
    Widget? title,
    List<Widget>? actions,
    bool hideGlobalActions = false,
  }) {
    final pane = NaviPane.of(context);
    _myPageIndex ??= pane.currentPage;
    if (pane.currentPage != _myPageIndex) {
      _topBarSig = null;
      return;
    }
    // 顶栏是否仍保留着上次注入的内容（没被换 tab / 别页清掉）。
    final stillInjected =
        identical(pane.pageLeadingNotifier.value, _injectedLeading) &&
        identical(pane.pageTitleNotifier.value, _injectedTitle) &&
        identical(pane.pageActionsNotifier.value, _injectedActions) &&
        pane.pageHideGlobalActionsNotifier.value == _injectedHideGlobal;
    if (_topBarSig == sig && stillInjected) return;
    _topBarSig = sig;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _myPageIndex == null) return;
      if (pane.currentPage != _myPageIndex) return;
      _injectedLeading = leading;
      _injectedTitle = title;
      _injectedActions = actions;
      _injectedHideGlobal = hideGlobalActions;
      pane.pageLeadingNotifier.value = leading;
      pane.pageTitleNotifier.value = title;
      pane.pageActionsNotifier.value = actions;
      pane.pageHideGlobalActionsNotifier.value = hideGlobalActions;
    });
  }

  void setFolder(bool isNetwork, String? folder) {
    setState(() {
      this.isNetwork = isNetwork;
      this.folder = folder;
    });
    _showFab.value = false; // 切到别的文件夹后从顶部开始，回顶按钮先让开内容
    // 内联切换视图与换 tab 同理：新视图从顶部开始看，底栏放回来。
    // 否则在总览滚到深处（底栏已被滚动收起）点进文件夹，底栏一直不出现。
    NaviPane.of(context).setBottomBarCollapsed(false);
    folderList?.update();
    appdata.implicitData['favoriteFolder'] = {
      'name': folder,
      'isNetwork': isNetwork,
    };
    appdata.writeImplicitData();
  }

  @override
  void initState() {
    var data = appdata.implicitData['favoriteFolder'];
    if (data != null) {
      folder = data['name'];
      isNetwork = data['isNetwork'] ?? false;
    }
    if (folder != null &&
        !isNetwork &&
        folder != _localAllFolderLabel &&
        !LocalFavoritesManager().existsFolder(folder!)) {
      folder = _localAllFolderLabel;
    }
    // FlClash 单页书架：打开收藏 Tab 直接进入「全部」书架，减少一层跳转。
    folder ??= _localAllFolderLabel;
    listen(LocalFavoritesManager(), _onFavoritesChanged);
    // 排序等设置变化时重刷书架。
    listen(appdata.settings, _onFavoritesChanged);
    super.initState();
  }

  @override
  void dispose() {
    _paneIndex?.removeListener(_onPaneIndexChanged);
    _scrollController.dispose();
    _showFab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 收藏页是角标的「家」：书架上每本本来就是收藏，再贴「已收藏」
    // 标签纯属噪音。整页关掉角标（发现/搜索等浏览场景照常显示），
    // 同时启用中性浅灰标签与封面 3px 细进度条；底色与顶栏/分类页完全拉通。
    return FavoriteBadgeScope.disabled(
      child: NeutralTagScope.enabledScope(
        child: ThinProgressScope.enabledScope(
          child: BookshelfLedgeScope.enabledScope(
            child: Stack(
        children: [
          // 常驻文件夹左栏已移除：NaviPane 在 >changePoint(600dp) 就提供侧栏
          // （600–840dp 折叠 72dp，>840dp 展开 224dp），而本页左栏原来只在
          // >720dp 出现 —— 两者必然叠成双层，窄左栏下方约九成是空白，内容被
          // 挤到屏幕右侧（平板实拍已证实）。文件夹切换统一走顶栏「文件夹」
          // 按钮的弹层（同一个 _LeftBar，含本地/网络管理菜单），宽窄屏交互
          // 一致，内容区也多出 256dp。
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: buildBody(),
            ),
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: ValueListenableBuilder<bool>(
              valueListenable: _showFab,
              builder: (context, visible, _) => AnimatedSwitcher(
                duration: kcReduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                reverseDuration: kcReduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                child: (visible && folder != null)
                    ? _buildScrollTopFab()
                    : const SizedBox(),
                transitionBuilder: (widget, animation) {
                  final tween = Tween<Offset>(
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
            ),
          ),
        ),
      ),
    );
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final current = n.metrics.pixels;
    if (current > _scrollPos && current != 0 && _showFab.value) {
      _showFab.value = false;
    } else if ((current < _scrollPos - 50 || current == 0) && !_showFab.value) {
      _showFab.value = true;
    }
    if (current > _scrollPos || current < _scrollPos - 50) {
      _scrollPos = current;
    }
    return false;
  }

  Widget _buildScrollTopFab() {
    return ScrollTopFab(
      avoidNavBar: true,
      heroTag: 'favoritesScrollTopFab',
      onPressed: () {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      },
    );
  }

  void showFolderSelector() {
    // 用 showGeneralDialog 统一动画：遮罩与卡片同步淡入 + 轻微缩放。
    // 系统默认 DialogRoute 只淡入卡片，遮罩首帧就已铺满，慢设备上会先闪一屏灰。
    final reduceMotion = kcReduceMotion(context);
    showGeneralDialog(
      context: App.mainNavigatorKey?.currentContext ?? context,
      barrierDismissible: true,
      barrierLabel: 'Folders'.tl,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, __) =>
          _FolderSelectorDialog(favPage: this),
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

  /// 复刻 _LeftBarState.findNetworkFolders：从已启用源的 favoriteData 键与
  /// settings['favorites'] 求交集，得到网络分组文件夹列表。
  ///
  /// 只保留**已登录**的源：网络收藏挂在账号下，未登录的源不可能有收藏，
  /// 而装源时 [_addAllPagesWithComicSource] 会自动把 favoriteData.key 写进
  /// settings['favorites']，不过滤的话文件夹选择器/胶囊行就会排出一列
  /// 点了只会报错的死入口（用户反馈）。
  List<String> _computeNetworkFolders() {
    final all = ComicSource.enabled()
        .where((e) => e.favoriteData != null && e.isLogged)
        .map((e) => e.favoriteData!.key)
        .toList();
    final settings = appdata.settings['favorites'];
    final net = <String>[];
    if (settings is List) {
      for (var p in settings) {
        if (p is String && all.contains(p) && !net.contains(p)) {
          net.add(p);
        }
      }
    }
    return net;
  }

  /// 收藏页右上角工具胶囊条 —— 唯一实现见 `components/tools_pill.dart`
  /// 的 [ToolsPill]（历史页等列表页共用同一套外观，别再复制一份）。
  Widget _favToolsPill(BuildContext context, List<Widget> children) {
    return ToolsPill(children: children);
  }

  /// 工具胶囊条内的单个图标按钮 —— 见 [ToolsPillButton]。
  Widget _toolIconButton(
    BuildContext context, {
    required dynamic icon,
    bool active = false,
    required VoidCallback onPressed,
    String? tooltip,
  }) {
    return ToolsPillButton(
      icon: icon,
      active: active,
      onPressed: onPressed,
      tooltip: tooltip,
    );
  }

  /// 工具胶囊条内的「更多」按钮 —— 见 [ToolsPillMoreButton]。
  ///
  /// 定位坑已收进组件内部：必须用按钮自身 context 取 RenderBox，
  /// 否则菜单会弹到屏幕左上角（点右边弹左边）。
  Widget _toolMoreButton(BuildContext context, List<MenuEntry> entries) {
    return ToolsPillMoreButton(entries: entries);
  }

  Widget buildBody() {
    final activeFolder = folder ?? _localAllFolderLabel;
    if (!isNetwork) {
      return _LocalFavoritesPage(
        folder: activeFolder,
        controller: _scrollController,
        key: PageStorageKey("local_$activeFolder"),
      );
    } else {
      var favoriteData = getFavoriteDataOrNull(activeFolder);
      if (favoriteData == null) {
        isNetwork = false;
        folder = _localAllFolderLabel;
        return buildBody();
      } else {
        return NetworkFavoritePage(
          favoriteData,
          controller: _scrollController,
          key: PageStorageKey("network_$activeFolder"),
        );
      }
    }
  }
}

abstract interface class FolderList {
  void update();

  void updateFolders();
}
