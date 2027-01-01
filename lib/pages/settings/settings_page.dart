import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/cache_manager.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/foundation/update_mirror.dart';
import 'package:kong_comic/pages/reading_stats_page.dart';
import 'package:kong_comic/utils/data.dart';
import 'package:kong_comic/utils/data_sync.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:kong_comic/utils/import_comic.dart';
import 'package:kong_comic/utils/app_update.dart';
import 'package:kong_comic/utils/auto_backup.dart';
import 'package:kong_comic/utils/notifications.dart';
import 'package:kong_comic/utils/power.dart';

part 'reader.dart';
part 'explore_settings.dart';
part 'setting_components.dart';
part 'appearance.dart';
part 'local_favorites.dart';
part 'app.dart';
part 'permissions.dart';
part 'about.dart';
part 'network.dart';
part 'download.dart';

class _SettingSearchEntry {
  final String title;
  final int category;
  final String? subtitle;
  final bool isCategory;

  /// 若目标页带分段 Tab（如合并后的阅读设置：0=画面与布局，1=翻页与交互），指定初始 Tab。
  final int subTab;

  /// 只参与匹配、不显示的补充词（英文选项名、同义词）。
  final String? keywords;

  const _SettingSearchEntry(
    this.title,
    this.category, {
    this.subtitle,
    this.isCategory = false,
    this.subTab = 0,
    this.keywords,
  });
}

/// 跨分类的设置项搜索索引。title / subtitle 为英文源串，运行时经 `.tl` 取本地化
/// 文本并同时用英文本体做匹配，保证中文界面下输入中文或英文都能命中。
const List<_SettingSearchEntry> _kSettingSearchIndex = [
  // 0 - Reader Settings (subTab 0: 画面与布局, subTab 1: 翻页与交互)
  _SettingSearchEntry("Tap to turn Pages", 0, subTab: 1),
  _SettingSearchEntry("Reverse tap to turn Pages", 0, subTab: 1),
  _SettingSearchEntry("Tap Zone Layout", 0, subTab: 1),
  _SettingSearchEntry("Page animation", 0, subTab: 1),
  _SettingSearchEntry("Reading mode", 0, subTab: 0),
  _SettingSearchEntry("Auto Webtoon detection", 0, subTab: 0),
  _SettingSearchEntry("Auto page turning interval", 0, subTab: 1),
  _SettingSearchEntry("Show single image on first page", 0, subTab: 0),
  _SettingSearchEntry("Long press zoom position", 0, subTab: 0),
  _SettingSearchEntry(
    "Double tap to zoom",
    0,
    subTab: 0,
    keywords: "double tap zoom 双击 放大",
  ),
  _SettingSearchEntry(
    "Long press to zoom",
    0,
    subTab: 0,
    keywords: "long press zoom 长按 放大",
  ),
  _SettingSearchEntry(
    "Image Fit Mode",
    0,
    subTab: 0,
    keywords: "fit width height screen 适应 拉伸",
  ),
  _SettingSearchEntry(
    "Image display scale",
    0,
    subTab: 0,
    keywords: "scale zoom percent 缩放 比例 显示大小",
  ),
  _SettingSearchEntry(
    "Limit image width",
    0,
    subTab: 0,
    keywords: "limit width continuous 宽度 限制",
  ),
  _SettingSearchEntry(
    "Webtoon side margin",
    0,
    subTab: 0,
    keywords: "webtoon margin padding 条漫 留白 边距",
  ),
  _SettingSearchEntry(
    "Turn page by volume keys",
    0,
    subTab: 1,
    keywords: "volume key 音量键 翻页",
  ),
  _SettingSearchEntry("Display time & battery info in reader", 0, subTab: 1),
  _SettingSearchEntry("Hide navigation while reading", 0, subTab: 1),
  _SettingSearchEntry("Show system status bar", 0, subTab: 1),
  _SettingSearchEntry("Keep screen on", 0, subTab: 1),
  _SettingSearchEntry("Screen orientation", 0, subTab: 1),
  _SettingSearchEntry("Quick collect image", 0, subTab: 1),
  _SettingSearchEntry("Custom Image Processing", 0, subTab: 0),
  _SettingSearchEntry(
    "Auto crop borders",
    0,
    subTab: 0,
    keywords: "auto crop border trim margin 自动裁白边 裁剪 白边",
  ),
  _SettingSearchEntry(
    "Night dim",
    0,
    subTab: 0,
    keywords: "night dim brightness dark overlay 夜间压暗 亮度 遮罩 护眼",
  ),
  _SettingSearchEntry(
    "Color filter",
    0,
    subTab: 0,
    keywords: "color filter warm grayscale invert 护眼滤镜 暖黄 黑白 反色",
  ),
  _SettingSearchEntry(
    "Number of images preloaded",
    0,
    subTab: 0,
    keywords: "preload cache 预加载 缓存图片",
  ),
  _SettingSearchEntry(
    "The number of pic in screen for landscape (Only Gallery Mode)",
    0,
    subTab: 0,
    keywords: "gallery grid landscape 网格 横屏 每屏",
  ),
  _SettingSearchEntry(
    "The number of pic in screen for portrait (Only Gallery Mode)",
    0,
    subTab: 0,
    keywords: "gallery grid portrait 网格 竖屏 每屏",
  ),
  _SettingSearchEntry("Show Page Number", 0, subTab: 1),
  _SettingSearchEntry("Show Chapter Comments", 0, subTab: 1),
  _SettingSearchEntry("Show Comments at Chapter End", 0, subTab: 1),
  _SettingSearchEntry("Reverse default chapter order", 0, subTab: 1),
  // 1 - Appearance
  _SettingSearchEntry(
    "Theme Mode",
    1,
    subtitle: "Follow system, light, dark, AMOLED",
    keywords:
        "theme mode dark light amoled night black system 主题 外观 深色 浅色 暗色 夜间 纯黑",
  ),
  _SettingSearchEntry(
    "Accent Theme",
    1,
    subtitle: "Vermilion, Ink Black",
    keywords:
        "accent theme color ink black monochrome vermilion 朱砂 强调色 主题 墨黑 黑白 配色",
  ),
  _SettingSearchEntry(
    "Home Style",
    1,
    subtitle: "Dashboard, Classic",
    keywords: "home style bento dashboard classic 主页 样式 仪表盘 经典 原版",
  ),
  _SettingSearchEntry(
    "Always dark reader background",
    1,
    keywords: "reader dark black background 阅读器 深色 暗底 纯黑 护眼",
  ),
  _SettingSearchEntry("Language", 5, subTab: 0, keywords: "language locale 语言 語言 语言切换"),
  // 2 - Explore & Shelf (subTab 0 = Explore, subTab 1 = Local Favorites)
  _SettingSearchEntry("Display mode of comic tile", 2, subTab: 0),
  _SettingSearchEntry("Show recommendations on explore", 2, subTab: 0),
  _SettingSearchEntry("Size of comic tile", 2, subTab: 0),
  _SettingSearchEntry("Explore Pages", 2, subTab: 0),
  _SettingSearchEntry("Category Pages", 2, subTab: 0),
  _SettingSearchEntry("Network Favorite Pages", 2, subTab: 0),
  _SettingSearchEntry("Search Sources", 2, subTab: 0),
  _SettingSearchEntry("Show favorite status on comic tile", 2, subTab: 0),
  _SettingSearchEntry("Show history on comic tile", 2, subTab: 0),
  _SettingSearchEntry("Keyword blocking", 2, subTab: 0),
  _SettingSearchEntry("Comment keyword blocking", 2, subTab: 0),
  _SettingSearchEntry("Default Search Target", 2, subTab: 0),
  _SettingSearchEntry("Auto Language Filters", 2, subTab: 0),
  _SettingSearchEntry("Load mode of comic list", 2, subTab: 0),
  _SettingSearchEntry("Show local favorites before network favorites", 2, subTab: 1),
  _SettingSearchEntry("Auto close favorite panel after operation", 2, subTab: 1),
  _SettingSearchEntry("Add new favorite to", 2, subTab: 1),
  _SettingSearchEntry("Move favorite after reading", 2, subTab: 1),
  _SettingSearchEntry("Quick Favorite", 2, subTab: 1),
  _SettingSearchEntry("Delete all unavailable local favorite items", 2, subTab: 1),
  _SettingSearchEntry("Click favorite item", 2, subTab: 1),
  _SettingSearchEntry("Home banner folders", 2, subTab: 1),
  // 3 - Download & Storage (subTab 0 = Download & Import, subTab 1 = Storage & Cache)
  _SettingSearchEntry(
    "Save chapters as CBZ",
    3,
    subTab: 0,
    subtitle: "Package each chapter as .cbz file after download",
  ),
  _SettingSearchEntry(
    "Auto-delete read chapters",
    3,
    subTab: 0,
    subtitle: "Delete downloaded chapter files automatically after finishing a chapter",
    keywords: "auto delete read chapter cleanup 已读下载自动清理 删除 清理",
  ),
  _SettingSearchEntry(
    "Per-source download threads",
    3,
    subTab: 0,
    subtitle: "Override concurrency for rate-limited sources",
    keywords: "per source rate limit threads concurrency 按源限流 线程 并发",
  ),
  _SettingSearchEntry(
    "Delete folder after CBZ packaging",
    3,
    subTab: 0,
    subtitle: "Keep only the .cbz file, remove the original folder",
  ),
  _SettingSearchEntry("Download Threads", 3, subTab: 0),
  _SettingSearchEntry("Import CBZ / ZIP / 7Z", 3, subTab: 0),
  _SettingSearchEntry(
    "Import archives from folder",
    3,
    subTab: 0,
    subtitle: "Batch import .cbz/.zip/.7z files",
  ),
  _SettingSearchEntry(
    "Import image folders",
    3,
    subTab: 0,
    subtitle: "Import folders containing images as comics",
  ),
  _SettingSearchEntry("Move comics into storage path", 3, subTab: 1),
  _SettingSearchEntry("Set New Storage Path", 3, subTab: 1),
  _SettingSearchEntry("Move to Current Storage Path", 3, subTab: 1),
  _SettingSearchEntry("Clear Cache", 3, subTab: 1),
  _SettingSearchEntry("Cache Limit", 3, subTab: 1),
  // 4 - Data & Backup
  _SettingSearchEntry("Export App Data", 4),
  _SettingSearchEntry("Import App Data", 4),
  _SettingSearchEntry(
    "Auto Backup",
    4,
    subtitle: "Periodically back up your data to the Download folder",
  ),
  _SettingSearchEntry("Auto-update comic sources", 4),
  _SettingSearchEntry("Backup Interval", 4),
  _SettingSearchEntry("Backup Retention", 4),
  _SettingSearchEntry("Back Up Now", 4),
  _SettingSearchEntry("Authorization Required", 4),
  _SettingSearchEntry("Webdav", 4, keywords: "webdav cloud sync 云同步 同步"),
  _SettingSearchEntry("Cloud Sync", 4, keywords: "webdav cloud sync 云同步 同步"),
  // 5 - General & System (subTab 0 = General, subTab 1 = Network, subTab 2 = Permissions)
  _SettingSearchEntry("Initial Page", 5, subTab: 0),
  _SettingSearchEntry(
    "Exit Confirmation",
    5,
    subTab: 0,
    subtitle: "Ask before exiting via back gesture at root",
  ),
  _SettingSearchEntry(
    "Incognito mode",
    5,
    subTab: 0,
    subtitle: "Pause recording reading and search history",
    keywords: "incognito private mode history 无痕模式 隐私 不记录历史",
  ),
  _SettingSearchEntry(
    "Reading Statistics",
    5,
    subTab: 0,
    subtitle: "Overview of read comics, activity, and top sources",
    keywords: "reading statistics stats chart 阅读统计 统计 趋势",
  ),
  _SettingSearchEntry("Proxy", 5, subTab: 1, keywords: "proxy http socks 代理 代理服务器"),
  _SettingSearchEntry("All files access", 5, subTab: 2),
  _SettingSearchEntry("Use Download/Comic", 5, subTab: 2),
  _SettingSearchEntry("Notifications", 5, subTab: 2),
  _SettingSearchEntry("Unrestricted battery usage", 5, subTab: 2),
  _SettingSearchEntry("Install unknown apps", 5, subTab: 2),
  // 6 - About
  _SettingSearchEntry("Check for updates on startup", 6),
  _SettingSearchEntry("Mirror template", 6),
  _SettingSearchEntry("Download sources", 6),
];

/// 分类列表的三段分组（7 个高内聚入口：3 + 2 + 2，一屏看全）。
const List<(int, int, String)> _kCategorySections = [
  (0, 3, "Reading & display"),
  (3, 5, "Download & data"),
  (5, 7, "System & about"),
];

/// 分类列表的段标题。只承担「粗定位」，所以比分类行小一号、颜色更淡，
/// 不去和下面 9 条分类抢注意力；左右内缩与分类行的内容左缘对齐。
class _SettingSectionLabel extends StatelessWidget {
  const _SettingSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kcRowInsetH, kcSpaceMd, kcRowInsetH, kcSpaceXs),
      child: Text(
        text,
        style: TextStyle(
          fontSize: kcCaption,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.4,
          color: cs.onSurfaceVariant.withValues(alpha: 0.5),
        ),
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialPage = -1, super.key});

  final int initialPage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with AutoListenMixin {
  int currentPage = -1;

  ColorScheme get colors => Theme.of(context).colorScheme;

  bool get enableTwoViews => context.width > 720;

  // 顺序必须与下面的 icons / _subtitles / _buildSettingsContent 完全一致。
  // 7 个高内聚入口（3 + 2 + 2）：减少迷路，一屏看全。
  List<String> _categories() => [
    "Reader Settings".tl,
    "Appearance".tl,
    "Explore & shelf".tl,
    "Download & storage".tl,
    "Data & backup".tl,
    "General & system".tl,
    "About".tl,
  ];

  final icons = <Widget>[
    KcIcon(Symbols.auto_stories_rounded, size: 24),
    KcIcon(Symbols.colorize_rounded, size: 24),
    KcIcon(Symbols.explore_rounded, size: 24),
    KcIcon(Symbols.download_rounded, size: 24),
    KcIcon(Symbols.cloud_sync_rounded, size: 24),
    KcIcon(Symbols.tune_rounded, size: 24),
    KcIcon(Symbols.info_rounded, size: 24),
  ];

  List<String> _subtitles() => [
    "Reading layout, gestures, interface".tl,
    "Theme mode, theme color, home".tl,
    "Comic display, search sources, local favorites".tl,
    "Download tasks, CBZ, storage path, cache".tl,
    "Backup & sync, account".tl,
    "Language, startup, proxy, permissions".tl,
    "Version, update, GitHub".tl,
  ];

  /// 设置首页右侧轻量状态值胶囊（阅读模式 / 主题 / 缓存大小 / WebDAV 状态）。
  (String, bool)? _statusFor(int id) {
    switch (id) {
      case 0:
        final mode = '${appdata.settings['readerMode'] ?? ''}';
        return (
          mode.startsWith('continuous') ? "Webtoon".tl : "Paged".tl,
          false,
        );
      case 1:
        final mode = '${appdata.settings['theme_mode'] ?? 'system'}';
        final label = switch (mode) {
          'light' => "Light".tl,
          'dark' => "Dark".tl,
          'amoled' => "AMOLED".tl,
          _ => "System".tl,
        };
        return (label, false);
      case 3:
        return (bytesToReadableString(CacheManager().currentSize), false);
      case 4:
        final raw = appdata.settings['webdav'];
        final configured =
            raw is List && raw.isNotEmpty && '${raw[0]}'.trim().isNotEmpty;
        return (configured ? "Configured".tl : "Not set".tl, configured);
      default:
        return null;
    }
  }

  bool _searchActive = false;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  List<_SettingSearchEntry> get _allSearchEntries {
    final cats = _categories();
    final subs = _subtitles();
    return <_SettingSearchEntry>[
      for (var i = 0; i < cats.length; i++)
        _SettingSearchEntry(cats[i], i, subtitle: subs[i], isCategory: true),
      ..._kSettingSearchIndex,
    ];
  }

  List<_SettingSearchEntry> _searchEntriesFor(String q) {
    q = q.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final out = <_SettingSearchEntry>[];
    for (final e in _allSearchEntries) {
      final t = e.title.tl.toLowerCase();
      final en = e.title.toLowerCase();
      final sub = e.subtitle?.tl.toLowerCase() ?? '';
      final kw = e.keywords?.toLowerCase() ?? '';
      if (t.contains(q) ||
          en.contains(q) ||
          sub.contains(q) ||
          kw.contains(q)) {
        out.add(e);
      }
    }
    return out;
  }

  void _openSearch() {
    setState(() => _searchActive = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    setState(() {
      _searchActive = false;
      _searchController.clear();
    });
  }

  String? _highlightTitle;
  int _initialSubTab = 0;

  void _goToCategory(int cat, {String? highlightTitle, int subTab = 0}) {
    setState(() {
      _searchActive = false;
      _searchController.clear();
      _highlightTitle = highlightTitle;
      _initialSubTab = subTab;
    });
    if (enableTwoViews) {
      setState(() => currentPage = cat);
    } else {
      context.to(
        () => _SettingsDetailPage(
          pageIndex: cat,
          highlightTitle: highlightTitle,
          initialSubTab: subTab,
        ),
      );
    }
  }

  @override
  void initState() {
    currentPage = widget.initialPage;
    listen(appdata.settings, _onSettingsChange);
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 宽屏进设置页时详情区原先恒为空（currentPage = -1 → SizedBox），
    // 实拍 53 里右侧 60% 白底就是它。默认落在第 0 类，胶囊与内容同时
    // 有选中态；窄屏仍是「点分类进子页」，不受影响。
    if (enableTwoViews && currentPage == -1) {
      currentPage = 0;
    }
  }

  void _onSettingsChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // 底色统一用 scaffoldBackgroundColor（浅色纯白），与玻璃顶栏的 tint 基色一致；
    // 之前用 colorScheme.surface（浅色下略带紫的 #FAF8FF），被顶栏的 66% 白叠加后
    // 提亮成 #FDFDFF，两者在交界处形成一条肉眼可见的分层色带。
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: buildBody(),
    );
  }

  Widget buildBody() {
    // 搜索态始终走单栏结果列表，胶囊 + 详情那套编排不参与搜索。
    if (enableTwoViews && !_searchActive) {
      // 骨架归一：宽屏不再叠「全局侧栏 + 设置 280dp 分类栏 + 空详情区」
      // 三层（实拍 53：右侧 60% 白底）。改为单一内容列：统一顶栏 +
      // 分类胶囊 + 当前分类详情，详情收敛到 kcContentMaxWidth 后居中。
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            _buildTopBar(),
            _buildCategoryChips(),
            const SizedBox(height: kcSpaceSm),
            Expanded(
              child: AnimatedSwitcher(
                duration: kcReduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                child: KeyedSubtree(
                  key: ValueKey<int>(currentPage),
                  child: KcPageContent(child: buildRight()),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return buildLeft();
  }

  /// 宽屏分类导航：11 类收成一行横向胶囊，取代原来独占 280dp 的第三层左栏。
  /// 胶囊本身是既有 KcPillChip（32dp 视觉 / 48dp 命中区），外观不变。
  Widget _buildCategoryChips() {
    final cats = _categories();
    return SizedBox(
      height: kcMinTapTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kcRowInsetH),
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: kcSpaceSm),
        itemBuilder: (context, i) => KcPillChip(
          label: cats[i],
          selected: i == currentPage,
          surface: true,
          onTap: () => setState(() => currentPage = i),
        ),
      ),
    );
  }

  /// 二级页统一顶栏：56dp、kcTitleMain、kcBackIconSize 返回键。
  /// 宽屏单栏与窄屏分类列表共用这一条，不再有两套 header。
  Widget _buildTopBar() {
    return Column(
      children: [
        SizedBox(height: MediaQuery.of(context).padding.top),
        SizedBox(
          height: kcRootTopBarHeight,
          child: Row(
            children: [
              const SizedBox(width: kcSpaceSm),
              Tooltip(
                message: "Back".tl,
                child: IconButton(
                  icon: const KcIcon(Symbols.chevron_left_rounded, size: kcBackIconSize),
                  onPressed: context.pop,
                ),
              ),
              const SizedBox(width: kcSpaceLg),
              Expanded(
                child: _searchActive
                    ? TextField(
                        controller: _searchController,
                        focusNode: _searchFocus,
                        onChanged: (_) => setState(() {}),
                        textInputAction: TextInputAction.search,
                        style: TextStyle(fontSize: kcSubtitle),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: "Search settings".tl,
                          hintStyle: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      )
                    : Text(
                        "Settings".tl,
                        style: const TextStyle(
                          fontSize: kcTitleMain,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
              const SizedBox(width: kcSpaceXs),
              IconButton(
                icon: KcIcon(_searchActive
                      ? Symbols.close_rounded
                      : Symbols.search_rounded, size: 22),
                tooltip: _searchActive ? "Close".tl : "Search settings".tl,
                onPressed: _searchActive ? _closeSearch : _openSearch,
              ),
              const SizedBox(width: kcSpaceSm),
            ],
          ),
        ),
        const SizedBox(height: kcSpaceXs),
      ],
    );
  }

  Widget buildLeft() {
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          _buildTopBar(),
          Expanded(child: buildCategories()),
        ],
      ),
    );
  }

  Widget buildCategories() {
    if (_searchActive) {
      return _buildSearchResults();
    }
    Widget buildItem(
      String name,
      String subtitle,
      int id, {
      required bool showDivider,
    }) {
      final bool selected = enableTwoViews && id == currentPage;
      final cs = Theme.of(context).colorScheme;
      final status = _statusFor(id);

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: selected ? kcSpaceSm : 0,
              vertical: selected ? kcSpaceXs : 0,
            ),
            child: Material(
              color: selected ? cs.onSurface : Colors.transparent,
              borderRadius: selected ? BorderRadius.circular(kcCardRadius) : null,
              clipBehavior: selected ? Clip.antiAlias : Clip.none,
              child: InkWell(
                onTap: () {
                  if (enableTwoViews) {
                    setState(() => currentPage = id);
                  } else {
                    context.to(() => _SettingsDetailPage(pageIndex: id));
                  }
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: selected ? kcSpaceMd : kcSpaceLg,
                    vertical: selected ? kcSpaceMd : 14,
                  ),
                  child: Row(
                    children: [
                      KcIcon(
                        (icons[id] as KcIcon).icon,
                        color: selected ? cs.surface : cs.onSurfaceVariant,
                        size: 20,
                      ),
                      const SizedBox(width: kcSpaceMd),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: kcBody,
                                fontWeight:
                                    selected ? FontWeight.w600 : FontWeight.w500,
                                color: selected ? cs.surface : cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: kcCaption,
                                color: selected
                                    ? cs.surface.withValues(alpha: 0.72)
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (status != null) ...[
                        const SizedBox(width: kcSpaceSm),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (status.$2) ...[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: selected
                                      ? cs.surface
                                      : kcStatusColor(context, ok: true),
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 112),
                              child: Text(
                                status.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: kcCaption,
                                  color: selected
                                      ? cs.surface.withValues(alpha: 0.82)
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(width: kcSpaceXs),
                      KcIcon(
                        Symbols.chevron_right_rounded,
                        color: selected
                            ? cs.surface.withValues(alpha: 0.8)
                            : cs.onSurfaceVariant.withValues(alpha: 0.45),
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (showDivider) const KcRowDivider(),
        ],
      );
    }

    final cats = _categories();
    final subs = _subtitles();

    Widget buildGroupCard(List<int> ids) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius22),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Material(
            color: kcTonalCard(context),
            borderRadius: BorderRadius.circular(kcRadius22),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var idx = 0; idx < ids.length; idx++)
                  buildItem(
                    cats[ids[idx]],
                    subs[ids[idx]],
                    ids[idx],
                    showDivider: idx < ids.length - 1,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final rows = <Widget>[];
    var covered = 0;
    for (final (start, end, label) in _kCategorySections) {
      rows.add(_SettingSectionLabel(label.tl));
      rows.add(buildGroupCard([for (var i = start; i < end; i++) i]));
      covered = end;
    }
    // 兜底：分段表写少了（新增分类却忘了改 _kCategorySections）时，剩下的
    // 分类仍然要出现 —— 否则那个页面会从根页静默消失，只能靠搜索才找得到。
    if (covered < cats.length) {
      rows.add(const SizedBox(height: kcSpaceMd));
      rows.add(buildGroupCard([for (var i = covered; i < cats.length; i++) i]));
    }
    return ListView(
      padding: EdgeInsets.only(
        top: 4,
        bottom: MediaQuery.of(context).padding.bottom + 16,
      ),
      children: rows,
    );
  }

  Widget buildRight() {
    if (currentPage == -1) {
      return const SizedBox();
    }
    // Render the selected settings page directly. Sub-pages reach a 2nd/3rd
    // level via `context.to`, which now resolves to the main (per-tab)
    // navigator — keeping the back stack symmetric with the narrow-screen
    // flow and the rest of the app.
    //
    // A separate nested Navigator used to live here. Because it was a
    // different navigator from the per-tab one, the outer PopScope in
    // navigation_bar.dart intercepted the system / predictive back gesture and
    // popped the whole SettingsPage off the per-tab stack, skipping the
    // in-page level. Returning from a 2nd/3rd-level settings page therefore
    // required multiple back presses (the same class of bug as the earlier
    // comments-page fix).
    return _buildSettingsContent(currentPage);
  }

  Widget _buildSettingsContent(int pageIndex) {
    final content = switch (pageIndex) {
      0 => ReaderSettings(
          section: ReaderSettingsSection.tabbed,
          initialTab: _initialSubTab,
        ),
      1 => const AppearanceSettings(),
      2 => _TabbedSettingsPage(
          title: "Explore & shelf".tl,
          initialTab: _initialSubTab,
          tabs: [
            ("Explore".tl, const ExploreSettings(embed: true)),
            ("Local Favorites".tl, const LocalFavoritesSettings(embed: true)),
          ],
        ),
      3 => _TabbedSettingsPage(
          title: "Download & storage".tl,
          initialTab: _initialSubTab,
          tabs: [
            ("Download & Import".tl, const DownloadSettings(embed: true)),
            (
              "Storage & cache".tl,
              const AppSettings(
                section: AppSettingsSection.storage,
                embed: true,
              ),
            ),
          ],
        ),
      4 => const AppSettings(section: AppSettingsSection.data),
      5 => _TabbedSettingsPage(
          title: "General & system".tl,
          initialTab: _initialSubTab,
          tabs: [
            (
              "General".tl,
              const AppSettings(
                section: AppSettingsSection.general,
                embed: true,
              ),
            ),
            ("Network".tl, const NetworkSettings(embed: true)),
            ("Permissions".tl, const PermissionsSettings(embed: true)),
          ],
        ),
      6 => const AboutSettings(),
      _ => throw UnimplementedError(),
    };
    return _SettingHighlightScope(
      highlightTitle: _highlightTitle,
      child: content,
    );
  }

  Widget _buildSearchResults() {
    final cs = Theme.of(context).colorScheme;
    final q = _searchController.text.trim();
    if (q.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            "Search settings".tl,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }
    final results = _searchEntriesFor(q);
    final cats = _categories();
    final subs = _subtitles();
    if (results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            "No results".tl,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        top: 8,
        bottom: MediaQuery.of(context).padding.bottom + 16,
      ),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final e = results[index];
        final selected = !e.isCategory && currentPage == e.category;
        final mainText = e.title.tl;
        // 条目自带副标题时优先用它（如「外观」列出四个模式名）；
        // 没有才退回分类名。否则搜「外观」会出现标题与副标题同名的一行。
        final subText = e.isCategory
            ? subs[e.category].tl
            : (e.subtitle?.tl ?? cats[e.category].tl);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd, vertical: 2),
          child: InkWell(
            borderRadius: BorderRadius.circular(kcCardRadius),
            onTap: () => _goToCategory(
              e.category,
              highlightTitle: e.isCategory ? null : e.title.tl,
              subTab: e.subTab,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kcCardRadius),
                border: Border.all(
                  color: selected
                      ? kcAccentColor(context).withValues(alpha: 0.3)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mainText,
                          style: TextStyle(
                            fontSize: kcSubtitle,
                            fontWeight: FontWeight.w600,
                            color: e.isCategory
                                ? kcAccentColor(context)
                                : cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subText,
                          style: TextStyle(
                            fontSize: kcCaption,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                  KcIcon(Symbols.chevron_right_rounded, color: cs.onSurfaceVariant.withValues(alpha: 0.4), size: 18),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }
}

class _SettingsDetailPage extends StatelessWidget {
  const _SettingsDetailPage({
    required this.pageIndex,
    this.highlightTitle,
    this.initialSubTab = 0,
  });

  final int pageIndex;
  final String? highlightTitle;
  final int initialSubTab;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: _SettingHighlightScope(
        highlightTitle: highlightTitle,
        child: _buildPage(),
      ),
    );
  }

  Widget _buildPage() {
    return switch (pageIndex) {
      0 => ReaderSettings(
          section: ReaderSettingsSection.tabbed,
          initialTab: initialSubTab,
        ),
      1 => const AppearanceSettings(),
      2 => _TabbedSettingsPage(
          title: "Explore & shelf".tl,
          initialTab: initialSubTab,
          tabs: [
            ("Explore".tl, const ExploreSettings(embed: true)),
            ("Local Favorites".tl, const LocalFavoritesSettings(embed: true)),
          ],
        ),
      3 => _TabbedSettingsPage(
          title: "Download & storage".tl,
          initialTab: initialSubTab,
          tabs: [
            ("Download & Import".tl, const DownloadSettings(embed: true)),
            (
              "Storage & cache".tl,
              const AppSettings(
                section: AppSettingsSection.storage,
                embed: true,
              ),
            ),
          ],
        ),
      4 => const AppSettings(section: AppSettingsSection.data),
      5 => _TabbedSettingsPage(
          title: "General & system".tl,
          initialTab: initialSubTab,
          tabs: [
            (
              "General".tl,
              const AppSettings(
                section: AppSettingsSection.general,
                embed: true,
              ),
            ),
            ("Network".tl, const NetworkSettings(embed: true)),
            ("Permissions".tl, const PermissionsSettings(embed: true)),
          ],
        ),
      6 => const AboutSettings(),
      _ => throw UnimplementedError(),
    };
  }
}

/// 合并后的多标签设置子页：无缝顶栏 + 轻量分段胶囊切换 + PageView 滑动切换。
///
/// tab 内容包 [_KeepAliveWrapper] 永久保活：与旧 IndexedStack 等价的
/// 「切走再切回状态不丢」语义（滚动位置、展开状态都保留），同时新增了
/// 左右滑动直接切 tab 的手势。
class _TabbedSettingsPage extends StatefulWidget {
  const _TabbedSettingsPage({
    required this.title,
    required this.tabs,
    this.initialTab = 0,
  });

  final String title;
  final List<(String, Widget)> tabs;
  final int initialTab;

  @override
  State<_TabbedSettingsPage> createState() => _TabbedSettingsPageState();
}

class _TabbedSettingsPageState extends State<_TabbedSettingsPage> {
  late int _index;
  late final PageController _pageController;
  bool _animatingToTab = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialTab.clamp(0, widget.tabs.length - 1);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void didUpdateWidget(covariant _TabbedSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab ||
        oldWidget.title != widget.title) {
      _index = widget.initialTab.clamp(0, widget.tabs.length - 1);
      // jumpToPage 需要页面已布局，didUpdateWidget 阶段直接调用会撞
      // 「scroll 位置在 build 期不可写」的断言，挪到帧尾执行。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pageController.hasClients) return;
        _pageController.jumpToPage(_index);
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Appbar(title: Text(widget.title)),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            kcSpaceLg,
            kcSpaceXs,
            kcSpaceLg,
            kcSpaceSm,
          ),
          child: KcChoiceTabBar(
            labels: [for (final t in widget.tabs) t.$1],
            index: _index,
            onChanged: (i) {
              if (_index == i) return;
              HapticFeedback.selectionClick();
              setState(() => _index = i);
              _animatingToTab = true;
              _pageController
                  .animateToPage(
                    i,
                    duration: kcReduceMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                  )
                  .whenComplete(() {
                    _animatingToTab = false;
                  });
            },
          ),
        ),
        Expanded(
          child: PageView(
            controller: _pageController,
            // allowImplicitScrolling 启用相邻页缓存 + 无障碍隐式翻页；
            // 配合子级的 _KeepAliveWrapper，3 tab 页的两端远端页也永久保活。
            allowImplicitScrolling: true,
            onPageChanged: (i) {
              if (_animatingToTab || _index == i) return;
              HapticFeedback.selectionClick();
              setState(() => _index = i);
            },
            children: [
              for (final t in widget.tabs) _KeepAliveWrapper(child: t.$2),
            ],
          ),
        ),
      ],
    );
  }
}

/// 让 [child] 在 PageView / 滚动视口里永久保活的轻量包装。
///
/// PageView 默认只保留当前页与相邻页；3 tab 的「通用与系统」页滑到两端时，
/// 最远的 tab 会被销毁，滚动位置与展开状态全部重置。包一层
/// [AutomaticKeepAliveClientMixin] 后所有 tab 都不销毁，等价于 IndexedStack。
class _KeepAliveWrapper extends StatefulWidget {
  const _KeepAliveWrapper({required this.child});

  final Widget child;

  @override
  State<_KeepAliveWrapper> createState() => _KeepAliveWrapperState();
}

class _KeepAliveWrapperState extends State<_KeepAliveWrapper>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
