import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/pages/categories_page.dart';
import 'package:kong_comic/pages/history_page.dart';
import 'package:kong_comic/pages/reading_stats_page.dart';
import 'package:kong_comic/pages/search_page.dart';
import 'package:kong_comic/pages/settings/settings_page.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/utils/translations.dart';

import '../components/components.dart';
import '../foundation/app.dart';
import '../foundation/consts.dart';
import 'explore_page.dart';
import 'favorites/favorites_page.dart';
import 'home_page.dart';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with AutoListenMixin {
  late final NaviObserver _observer;

  GlobalKey<NavigatorState>? _navigatorKey;

  void to(Widget Function() widget, {bool preventDuplicate = false}) async {
    if (preventDuplicate) {
      var page = widget();
      if ("/${page.runtimeType}" == _observer.routes.last.toString()) return;
    }
    _navigatorKey!.currentContext!.to(widget);
  }

  void back() {
    _navigatorKey!.currentContext!.pop();
  }

  @override
  void initState() {
    _observer = NaviObserver();
    _navigatorKey = GlobalKey();
    App.mainNavigatorKey = _navigatorKey;
    // 导入的 appdata 可能带着选项之外的值，越界会让 `_pages[index]`
    // 直接 RangeError 红屏，这里夹到有效范围。
    final savedIndex = int.tryParse(
      appdata.settings['initialPage'].toString(),
    );
    index = (savedIndex ?? kHomeTabIndex).clamp(0, _pages.length - 1);
    // MainPage 挂在主干 Navigator 路由里，App.forceRebuild()（作用于 MyApp）
    // 不会重建本 State，导致顶栏 paneActions 缓存的布局切换图标不刷新。
    // 改为直接监听 settings，任何 comicDisplayMode 变化都让本页重建并刷新图标/文案。
    _displayMode = _readDisplayMode();
    _incognitoMode = _readIncognitoMode();
    listen(appdata.settings, _onSettingsChanged);
    super.initState();
  }

  /// 上一次重建时用到的布局模式。
  ///
  /// `appdata.settings` 是整张 Settings 表的 ChangeNotifier，阅读进度、任意开关
  /// 都会 notify —— 无条件 `setState` 等于每次翻页退出都重建整棵 tab 树（5 个页面
  /// 全在重建范围内）。只有真的影响顶栏图标的键变了才需要重建。
  String _displayMode = '';
  bool _incognitoMode = false;

  String _readDisplayMode() =>
      appdata.settings['comicDisplayMode']?.toString() ?? 'brief';

  bool _readIncognitoMode() => appdata.settings['incognitoMode'] == true;

  void _onSettingsChanged() {
    final mode = _readDisplayMode();
    final incognito = _readIncognitoMode();
    if (mode == _displayMode && incognito == _incognitoMode) return;
    _displayMode = mode;
    _incognitoMode = incognito;
    if (mounted) setState(() {});
  }

  final _pages = [
    const CategoriesPage(key: PageStorageKey('categories')),
    const FavoritesPage(key: PageStorageKey('favorites')),
    const HomePage(),
    const ExplorePage(key: PageStorageKey('explore')),
    const HistoryPage(key: PageStorageKey('history')),
  ];

  var index = kHomeTabIndex; // 默认落在主页，页序见 kHomeTabIndex

  /// 列表/网格切换放到全局顶栏，除主页外所有根页都能切换。
  /// comicDisplayMode 本来就是全局设置，没必要每个源/每个页单独加入口。
  /// 主页是轮播推荐、不是漫画网格，切换布局对它无意义，故排除。
  bool get _showLayoutToggle => _pages[index] is! HomePage;

  /// 当前是否为详细列表模式（detailed）。否则为简洁网格（brief）。
  /// 读缓存值而不是直接读 settings：`_onSettingsChanged` 只在它真的变了才重建，
  /// 两者必须同源，否则图标会闪成「已切换」而列表还是旧布局。
  bool get _isDetailedLayout => _displayMode != 'brief';

  @override
  Widget build(BuildContext context) {
    return NaviPane(
      initialPage: index,
      observer: _observer,
      navigatorKey: _navigatorKey!,
      paneItems: [
        PaneItemEntry(
          label: 'Categories'.tl,
          icon: const KcIcon(Symbols.grid_view_rounded, size: 22),
          activeIcon: const KcIcon(Symbols.grid_view_rounded, size: 22, filled: true),
        ),
        PaneItemEntry(
          label: 'Favorites'.tl,
          icon: const KcIcon(Symbols.favorite_rounded, size: 22),
          activeIcon: const KcIcon(Symbols.favorite_rounded, size: 22, filled: true),
        ),
        PaneItemEntry(
          label: 'Home'.tl,
          icon: const KcIcon(Symbols.home_rounded, size: 22),
          activeIcon: const KcIcon(Symbols.home_rounded, size: 22, filled: true),
        ),
        PaneItemEntry(
          label: 'Explore'.tl,
          icon: const KcIcon(Symbols.explore_rounded, size: 22),
          activeIcon: const KcIcon(Symbols.explore_rounded, size: 22, filled: true),
        ),
        PaneItemEntry(
          label: 'History'.tl,
          icon: const KcIcon(Symbols.schedule_rounded, size: 22),
          activeIcon: const KcIcon(Symbols.schedule_rounded, size: 22, filled: true),
        ),
      ],
      onPageChanged: (i) {
        setState(() {
          index = i;
        });
      },
      paneActions: [
        if (_incognitoMode)
          PaneActionEntry(
            icon: KcIcon(
              Symbols.visibility_off_rounded,
              size: 22,
              color: kcBrandAdaptive(context),
            ),
            label: "Incognito on".tl,
            onTap: () {
              appdata.settings['incognitoMode'] = false;
              appdata.saveData();
              context.showMessage(message: "Incognito off".tl);
            },
          ),
        if (_pages[index] is HomePage)
          PaneActionEntry(
            icon: const KcIcon(Symbols.bar_chart_rounded, size: 22),
            label: "Reading Statistics".tl,
            onTap: () => showReadingStatsDialog(context),
          ),
        if (_showLayoutToggle)
          PaneActionEntry(
            // 与收藏 / 历史页同一颗图标：形状即当前布局，点击淡入切换成另一种。
            // 旧的「换图标」写法只画出目标态，用户看不出现在是什么布局。
            icon: LayoutGlyphIcon(detailed: _isDetailedLayout, size: 22),
            label: _isDetailedLayout
                ? "Switch to grid view".tl
                : "Switch to list view".tl,
            onTap: () {
              appdata.settings['comicDisplayMode'] = _isDetailedLayout
                  ? 'brief'
                  : 'detailed';
              appdata.saveData();
            },
          ),
        PaneActionEntry(
          icon: KcIcon(Symbols.search_rounded, size: 22),
          label: "Search".tl,
          onTap: () {
            to(() => const SearchPage(), preventDuplicate: true);
          },
        ),
        PaneActionEntry(
          icon: KcIcon(Symbols.settings_rounded, size: 22),
          label: "Settings".tl,
          onTap: () {
            to(() => const SettingsPage(), preventDuplicate: true);
          },
        ),
      ],
      pageBuilder: (index) {
        return _pages[index];
      },
      // 5 个根 tab 全部走 NaviPane 的共享顶栏：收藏 / 历史通过
      // pageTitle / pageActions / pageHideGlobalActionsNotifier 注入标题与
      // 工具胶囊，不再自绘整条顶栏，因此不需要「隐藏共享顶栏」的页索引名单。
    );
  }
}
