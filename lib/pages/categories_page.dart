import 'package:flutter/material.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/pages/ranking_page.dart';
import 'package:kong_comic/pages/settings/settings_page.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/utils/translations.dart';

import 'comic_source_page.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage>
    with
        TickerProviderStateMixin,
        AutomaticKeepAliveClientMixin<CategoriesPage>,
        AutoListenMixin {
  var categories = <String>[];

  late TabController controller;

  /// 重算「要显示哪些分类页」。
  ///
  /// 两个来源会改变这份列表：`appdata.settings['categories']` 里用户的配置，
  /// 以及**已启用源**的集合。后者以前没人监听 —— 用户在源设置里禁用/删除一个
  /// 源之后，`categories` 仍留着它的 key，而 [_CategoryPage] 的
  /// `getCategoryDataWithKey` 找不到就 `throw`，整页红屏。现在连同
  /// [ComicSourceManager] 一起听。
  void _reloadCategories({required bool notify}) {
    var categories = List.from(
      appdata.settings["categories"],
    ).whereType<String>().toList();
    final allCategories = ComicSource.enabled()
        .map((e) => e.categoryData?.key)
        .whereType<String>()
        .toSet();
    categories = categories
        .where((element) => allCategories.contains(element))
        .toList();
    _sortBySourceOrder(categories);
    if (categories.isEqualTo(this.categories)) return;

    if (notify) {
      setState(() {
        this.categories = categories;
      });
    } else {
      this.categories = categories;
    }
    // Dispose the previous one, otherwise every change leaks the
    // AnimationController + Ticker that TabController owns internally.
    // 长度变了必须换一个：TabBarView 与 AppTabBar 都按 controller.length 断言。
    controller.dispose();
    controller = TabController(length: categories.length, vsync: this);
  }

  /// Sorts category keys by their owning source's position in [sourceOrder],
  /// preserving relative order within the same source.
  ///
  /// Dart 的 `List.sort` **不是稳定排序**（introsort），所以「同源分类保持
  /// 声明顺序」不能靠运气：显式用原始下标做第二比较键，否则多个同类源之间
  /// 的分类顺序会在每次启动时重新洗牌（源里声明顺序通常有意义，比如「每日
  /// 更新」应排在「完结」前面）。
  void _sortBySourceOrder(List<String> list) {
    final order = appdata.settings['sourceOrder'];
    final originalIndex = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      originalIndex.putIfAbsent(list[i], () => i);
    }

    int orderOf(String key) {
      for (var s in ComicSource.enabled()) {
        if (s.categoryData?.key == key) {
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

  @override
  void initState() {
    super.initState();
    // 先建一个空 controller：[_reloadCategories] 会 dispose 掉它并按实际数量
    // 重建（它自己也可能是「无变化直接 return」，那时留空更安全）。
    controller = TabController(length: 0, vsync: this);
    _reloadCategories(notify: false);
    listen(appdata.settings, _onSourcesChanged);
    // 源被启用 / 禁用 / 排序变化时，分类页的 key 集合会变，必须跟着重算。
    listen(ComicSourceManager(), _onSourcesChanged);
  }

  void _onSourcesChanged() {
    if (mounted) _reloadCategories(notify: true);
  }

  void addPage() {
    showPopUpWidget(App.rootContext, setCategoryPagesWidget());
  }

  @override
  void dispose() {
    // 先释放自持资源，再 super.dispose()（AutoListenMixin 的自动注销在 super 里）。
    controller.dispose();
    super.dispose();
  }

  Widget buildEmpty() {
    if (ComicSource.isEmpty) {
      return EmptyState(
        title: "No Category Pages".tl,
        subtitle: "Please add some comic sources first".tl,
        actionLabel: "Manage".tl,
        onAction: () => context.to(() => const ComicSourcePage()),
      );
    }
    return EmptyState(
      title: "No Category Pages".tl,
      subtitle: "Please check your source settings".tl,
      actionLabel: "Manage".tl,
      onAction: addPage,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (categories.isEmpty) {
      return buildEmpty();
    }

    return Material(
      // 整页（标签栏 + 内容）一起从系统返回手势里让出**顶部一条带**：
      // [kSystemGestureExclusionBand] 之内贴边横滑 = 切分类（系统不接管），
      // 之下贴边横滑 = 系统返回（滑动退出）。压到子页面下面时立刻撤销，
      // 让子页的边缘侧滑返回照常工作。
      child: SystemGestureExclusion(
        enabled: NaviPane.of(context).isRootTabPage,
        excludeHeight: kSystemGestureExclusionBand,
        child: Column(
          children: [
            AppTabBar(
              controller: controller,
              key: PageStorageKey(categories.toString()),
              tabs: categories.map((e) {
                String title = e;
                try {
                  title = getCategoryDataWithKey(e).title;
                } catch (e) {
                  //
                }
                // 与页面内标题一致，统一走 .tl 翻译
                return Tab(text: title.tl, key: Key(e));
              }).toList(),
              actionButton: TabActionButton(
                icon: KcIcon(Symbols.add_circle_rounded, size: 18),
                text: "Add".tl,
                onPressed: addPage,
              ),
            ).paddingTop(context.padding.top),
            Expanded(
              // 手指横滑切分类**重新打开**（上一版因边缘冲突整体关掉过）。
              // 冲突现在由上面那条手势排除带解决：顶部条带内系统不抢手势，
              // 从那里贴边起手也只会切分类，不会再弹「确认退出」。
              child: TabBarView(
                controller: controller,
                children: categories.map((e) => _CategoryPage(e)).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

typedef ClickTagCallback = void Function(String, String?);

/// 单个分类页：筛选条（地区 / 题材 / 进度……每组一行横滑胶囊）+ 结果网格。
///
/// 旧版是「彩色标签云，点一个标签跳进新页」。现在筛选条和结果同屏：点击带
/// `category` 目标的胶囊，直接在下方网格加载该分类的漫画；`search` 等其他目标
/// 仍走原跳转。顶部 TabBar 与底部 dock 不动。
class _CategoryPage extends StatefulWidget {
  const _CategoryPage(this.category);

  final String category;

  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<_CategoryPage> {
  String get category => widget.category;

  CategoryData get data => getCategoryDataWithKey(category);

  /// 当前生效的分类目标；同一时刻整页只有一颗胶囊处于选中态。
  PageJumpTarget? _active;
  String _activeKey = '';
  String _activeLabel = '';
  List<String> _optionsValue = [];

  String findComicSourceKey() {
    for (var source in ComicSource.enabled()) {
      if (source.categoryData?.key == category) {
        return source.key;
      }
    }
    return "";
  }

  bool _isCategoryTarget(PageJumpTarget t) =>
      t.page == 'category' && t.attributes?['category'] is String;

  List<CategoryComicsOptions> _optionsFor(
    CategoryComicsData cd,
    String categoryName,
  ) {
    final all = cd.options;
    if (all == null) return const [];
    return all.where((e) {
      if (e.notShowWhen.contains(categoryName)) return false;
      if (e.showWhen != null) return e.showWhen!.contains(categoryName);
      return true;
    }).toList();
  }

  void _activate(
    PageJumpTarget target,
    String key,
    String label,
    CategoryComicsData cd,
  ) {
    final name = target.attributes!['category'] as String;
    final opts = _optionsFor(cd, name);
    final preset = List<String>.from(target.attributes?['options'] ?? []);
    _active = target;
    _activeKey = key;
    _activeLabel = label;
    _optionsValue = [
      for (var i = 0; i < opts.length; i++)
        preset.elementAtOrNull(i) ??
            (opts[i].options.isEmpty ? '' : opts[i].options.keys.first),
    ];
  }

  /// 首次进入时默认选中第一组里第一颗可加载的分类（通常是「全部」）。
  void _ensureDefault(
    List<BaseCategoryPart> parts,
    String sourceKey,
    CategoryComicsData? cd,
  ) {
    if (_active != null || cd == null) return;
    for (var p = 0; p < parts.length; p++) {
      final items = parts[p].categories;
      for (var i = 0; i < items.length; i++) {
        if (_isCategoryTarget(items[i].target)) {
          _activate(
            items[i].target,
            '$p:${items[i].label}',
            items[i].label.ts(sourceKey),
            cd,
          );
          return;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 缓存一次：`data` 是个 getter，每次访问都会重新遍历已启用的源。
    final data = this.data;
    final sourceKey = findComicSourceKey();
    final cd = ComicSource.find(sourceKey)?.categoryComicsData;
    _ensureDefault(data.categories, sourceKey, cd);

    final header = _buildHeader(context, data, sourceKey, cd);
    final bottomGap = NaviPane.of(context).bottomBarHeight;

    final active = _active;
    if (cd == null || active == null) {
      // 源没有「分类漫画」能力：退回纯筛选条，点击照旧跳转。
      return SingleChildScrollView(
        key: PageStorageKey('category_scroll_$category'),
        padding: EdgeInsets.only(bottom: bottomGap),
        child: header,
      );
    }

    final name = active.attributes!['category'] as String;
    final param = active.attributes?['param'] as String?;
    final values = List<String>.of(_optionsValue);
    return ComicList(
      key: Key('$category|$_activeKey|$values'),
      leadingSliver: header.toSliver(),
      errorLeading: header,
      trailingSliver: SizedBox(height: bottomGap).toSliver(),
      loadPage: (i) => cd.load(name, param, values, i),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    CategoryData data,
    String sourceKey,
    CategoryComicsData? cd,
  ) {
    final cs = Theme.of(context).colorScheme;
    final children = <Widget>[];

    if (data.enableRankingPage || data.buttons.isNotEmpty) {
      children.add(
        _chipRow([
          if (data.enableRankingPage)
            _FilterChip(
              label: "Ranking".tl,
              selected: false,
              onTap: () =>
                  context.to(() => RankingPage(categoryKey: data.key)),
            ),
          for (var b in data.buttons)
            _FilterChip(
              label: b.label.tl,
              selected: false,
              onTap: b.onTap,
            ),
        ]),
      );
    }

    for (var p = 0; p < data.categories.length; p++) {
      final part = data.categories[p];
      final items = part.categories;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            kcRowInsetH,
            kcSpaceMd,
            kcRowInsetH,
            0,
          ),
          child: Row(
            children: [
              Text(
                part.title.tl,
                style: TextStyle(
                  fontSize: kcCaption,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (part.enableRandom)
                InkResponse(
                  onTap: () {
                    (part as RandomCategoryPart).refresh();
                    setState(() {});
                  },
                  child: Semantics(
                    button: true,
                    label: "Refresh".tl,
                    child: Padding(
                      padding: const EdgeInsets.all(kcSpaceXs),
                      child: KcIcon(Symbols.refresh_rounded, size: 16, color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      children.add(
        _chipRow([
          for (var i = 0; i < items.length; i++)
            _FilterChip(
              label: items[i].label.ts(sourceKey),
              selected: _activeKey == '$p:${items[i].label}',
              onTap: () => _onTapItem(p, items[i], sourceKey, cd),
            ),
        ]),
      );
    }

    // 结果条：当前分类 + 筛选入口（源声明了 options 才出现）。
    final active = _active;
    if (cd != null && active != null) {
      final opts = _optionsFor(cd, active.attributes!['category'] as String);
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            kcRowInsetH,
            kcSpaceSm,
            kcRowInsetH,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _activeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ),
              if (opts.isNotEmpty)
                KcPillChip(
                  label: "Filter".tl,
                  selected: false,
                  showArrow: true,
                  onTap: () => _showOptionsSheet(context, opts, sourceKey),
                ),
            ],
          ),
        ),
      );
      children.add(
        Divider(height: kcSpaceSm, thickness: kcHairline,
            color: kcHairlineColor(context)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  void _onTapItem(
    int part,
    CategoryItem item,
    String sourceKey,
    CategoryComicsData? cd,
  ) {
    if (cd != null && _isCategoryTarget(item.target)) {
      setState(() {
        _activate(item.target, '$part:${item.label}', item.label.ts(sourceKey), cd);
      });
      return;
    }
    // 分类项可能被点击时 App 已重建过 navigator：用 `?.` + 判空，别用 `!`。
    final navContext = App.mainNavigatorKey?.currentContext;
    if (navContext == null) return;
    item.target.jump(navContext);
  }

  Widget _chipRow(List<Widget> chips) {
    return SizedBox(
      height: kcMinTapTarget,
      child: ListView.separated(
        clipBehavior: Clip.none,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kcRowInsetH),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: kcSpaceSm),
        itemBuilder: (_, i) => Center(child: chips[i]),
      ),
    );
  }

  void _showOptionsSheet(
    BuildContext context,
    List<CategoryComicsOptions> opts,
    String sourceKey,
  ) {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final sheetCs = Theme.of(sheetContext).colorScheme;
          final isDark = sheetCs.brightness == Brightness.dark;
          return Container(
            decoration: BoxDecoration(
              color: isDark
                  ? sheetCs.surfaceContainerHigh
                  : kcTonalCard(sheetContext),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(kcSurfaceRadius),
              ),
            ),
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                // 给 sheet 内容一个确定宽度，避免 Wrap 在 loose 约束下收缩成单列
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(sheetContext).width,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    kcRowInsetH,
                    kcSpaceSm,
                    kcRowInsetH,
                    kcSpaceLg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: kcSpaceSm),
                          decoration: BoxDecoration(
                            color: sheetCs.onSurface.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(kcPillRadius),
                          ),
                        ),
                      ),
                      for (var g = 0; g < opts.length; g++) ...[
                    if (opts[g].label.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: kcSpaceSm,
                          bottom: kcSpaceXs,
                        ),
                        child: Text(
                          opts[g].label.ts(sourceKey),
                          style: TextStyle(
                            fontSize: kcCaption,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    LayoutBuilder(
                      builder: (ctx, constraints) {
                        final entries = opts[g].options.entries.toList();
                        const minChipWidth = 96.0;
                        final crossCount = ((constraints.maxWidth + kcSpaceSm) /
                                (minChipWidth + kcSpaceSm))
                            .floor()
                            .clamp(1, 6);
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossCount,
                            mainAxisExtent: kcMinTapTarget + kcSpaceXs,
                            crossAxisSpacing: kcSpaceSm,
                            mainAxisSpacing: 0,
                          ),
                          itemCount: entries.length,
                          itemBuilder: (_, i) {
                            final e = entries[i];
                            return Align(
                              alignment: Alignment.centerLeft,
                              widthFactor: 1,
                              child: KcPillChip(
                              label: e.value.tl,
                              selected:
                                  g < _optionsValue.length &&
                                  _optionsValue[g] == e.key,
                              onTap: () {
                                if (g >= _optionsValue.length ||
                                    _optionsValue[g] == e.key) {
                                  return;
                                }
                                setSheet(() {});
                                setState(() => _optionsValue[g] = e.key);
                              },
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
        },
      ),
    );
  }
}

/// 分类筛选胶囊：未选 = 冷灰画布上的纯白胶囊（带极轻投影）；选中 = 实心品牌红 + 纯白字。
/// AMOLED 下 [kcAccentColor] 自动退化为灰阶高亮。
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected ? kcAccentColor(context) : cs.surfaceContainerLow;
    // 选中态不用外发光红阴影（此前 10dp 红阴影在 48dp ListView 底部被裁切出
    // 一条明显的分层线）；未选中态保留极轻 Clash 阴影即可。
    final shadow = selected ? null : kcClashChipShadow(context);
    return Semantics(
      button: true,
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcPillRadius),
          boxShadow: shadow,
        ),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(kcPillRadius),
          child: InkWell(
            borderRadius: BorderRadius.circular(kcPillRadius),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kcSpaceLg,
                vertical: kcSpaceSm,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: kcBody,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? kcOnAccentColor : cs.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
