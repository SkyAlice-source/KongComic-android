part of 'comic_source_page.dart';

class _ComicSourceCard extends StatefulWidget {
  const _ComicSourceCard({
    super.key,
    required this.source,
    required this.index,
    required this.edit,
    required this.update,
    required this.delete,
    this.selecting = false,
    this.selected = false,
    this.onToggleSelect = _noopToggle,
    this.health = '',
    this.healthDetail = '',
    this.disabled = false,
    this.onToggleDisabled = _noopDisable,
    this.onTest = _noopTest,
    this.reorderable = true,
    required this.pinToTop,
  });

  final ComicSource source;

  /// 是否显示拖动手柄。
  ///
  /// 列表在筛选状态下 `onReorderItem` 被换成了空函数（拖完必定回弹），手柄
  /// 还显示的话，用户会以为排序功能坏了 —— 干脆不提供。
  final bool reorderable;

  /// Position of this source in the current (ordered) list; consumed by the
  /// [ReorderableDragStartListener] to start a drag.
  final int index;

  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  /// Whether the parent is in batch-selection mode.
  final bool selecting;

  /// Whether this source is currently selected.
  final bool selected;

  /// Toggles selection of this source (only used in selection mode).
  final void Function(ComicSource source) onToggleSelect;

  /// Connectivity test result for this source: '', 'testing', 'ok', 'fail'.
  final String health;

  /// Optional detail for a failed connectivity test (e.g. HTTP status code).
  final String healthDetail;

  /// Whether this source is currently disabled (hidden across the app).
  final bool disabled;

  final void Function(ComicSource source) onToggleDisabled;
  final void Function(ComicSource source) onTest;
  final void Function(ComicSource source) pinToTop;

  @override
  State<_ComicSourceCard> createState() => _ComicSourceCardState();
}

void _noopToggle(ComicSource _) {}
void _noopDisable(ComicSource _) {}
void _noopTest(ComicSource _) {}

class _ComicSourceCardState extends State<_ComicSourceCard> {
  ComicSource get source => widget.source;

  /// Whether this source's settings/account block is expanded.
  bool _expanded = false;

  /// True while this card's own 「更新」 is running, so a second tap cannot
  /// start a concurrent update of the same source.
  bool _updating = false;

  Future<void> _updateSource() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await ComicSourcePage.update(source);
    } catch (e, s) {
      // ComicSourcePage.update already surfaces its own errors when it owns
      // the loading dialog; this is the belt-and-braces case.
      Log.error("Update comic source", e, s);
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  /// Whether expanding this card would show anything at all. A source that is
  /// only a search endpoint would otherwise render an empty bordered panel.
  bool get _hasDetailContent =>
      source.explorePages.isNotEmpty ||
      source.categoryData != null ||
      source.favoriteData != null ||
      source.searchPageData != null ||
      // settings 永远是非空 Map（解析器保证无配置时是 {}），写 `!= null` 等于
      // 恒真 —— 注释里想避免的「空面板」保护从来没生效过。
      (source.settings?.isNotEmpty ?? false) ||
      source.account != null;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 用 kcBrandAdaptive：浅色品牌红、深色亮珊瑚红、AMOLED 亮灰，避免 AMOLED 下
    // kcAccentColor 退化成深灰导致选中边框、展开竖线与更新按钮文字几乎隐形。
    final accent = kcBrandAdaptive(context);
    // 卡片态：批量选中 → 强调色描边 + 薄染底（设置页选中卡的做法）；
    // 只是展开 → 只把描边换成强调色，不染底（整块面板染红会被读成报错）。
    final selected = widget.selecting && widget.selected;
    final expanded = _expanded && !widget.selecting;

    return Opacity(
      opacity: widget.disabled ? 0.62 : 1.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg, vertical: kcSpace6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius22),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: selected
                  ? accent.withValues(alpha: isDark ? 0.10 : 0.055)
                  : cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(kcRadius22),
              border: (selected || expanded)
                  ? Border.all(
                      color: accent.withValues(alpha: selected ? 0.55 : 0.35),
                      width: kcHairline,
                    )
                  : (isDark
                      ? Border.all(
                          color: kcTonalBorder(context),
                          width: kcHairline,
                        )
                      : null),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (widget.selecting)
                      Checkbox(
                        value: widget.selected,
                        onChanged: (_) => widget.onToggleSelect(source),
                      )
                    else if (widget.reorderable)
                      ReorderableDragStartListener(
                        index: widget.index,
                        child: Tooltip(
                          message: "Drag to reorder".tl,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, kcSpaceSm, 2, kcSpaceSm),
                            child: KcIcon(Symbols.drag_indicator_rounded, size: 16, color: cs.onSurfaceVariant.withValues(alpha: 0.4)),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: kcSpaceLg),
                    Expanded(
                      child: InkWell(
                        onTap: widget.selecting
                            ? () => widget.onToggleSelect(source)
                            : () => setState(() => _expanded = !_expanded),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 4,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  source.name,
                                  style: TextStyle(
                                    fontSize: kcSubtitle,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: kcSpace6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.surface,
                                  borderRadius: BorderRadius.circular(kcRadius6),
                                ),
                                child: Text(
                                  "v${source.version}",
                                  style: TextStyle(
                                    fontSize: kcFont11,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              if (source.account != null) ...[
                                const SizedBox(width: kcSpace6),
                                AppBadge(
                                  source.isLogged
                                      ? "Logged in".tl
                                      : "Login required".tl,
                                  type: source.isLogged
                                      ? AppBadgeType.success
                                      : AppBadgeType.warning,
                                  fontSize: kcFont11,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!widget.selecting)
                      Padding(
                        padding: const EdgeInsets.only(right: kcSpaceXs),
                        child: KcSwitch(
                          value: !widget.disabled,
                          semanticLabel: source.name,
                          onChanged: (_) => widget.onToggleDisabled(source),
                        ),
                      ),
                    if (!widget.selecting)
                      Tooltip(
                        message: "More".tl,
                        child: IconButton(
                          icon: KcIcon(
                            Symbols.more_horiz_rounded,
                            size: 18,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.65),
                          ),
                          onPressed: () {
                            showMenuX(
                              context,
                              Offset.zero,
                              [
                                MenuEntry(
                                  icon: const KcIcon(
                                    Symbols.edit_rounded,
                                    size: 18,
                                  ),
                                  text: "Edit".tl,
                                  onClick: () => widget.edit(source),
                                ),
                                MenuEntry(
                                  icon: const KcIcon(
                                    Symbols.refresh_rounded,
                                    size: 18,
                                  ),
                                  text: "Update".tl,
                                  onClick: () => widget.update(source),
                                ),
                                MenuEntry(
                                  icon: const KcIcon(
                                    Symbols.link_rounded,
                                    size: 18,
                                  ),
                                  text: "Test".tl,
                                  onClick: () => widget.onTest(source),
                                ),
                                MenuEntry(
                                  icon: KcIcon(
                                    widget.disabled
                                        ? Symbols.check_circle_rounded
                                        : Symbols.cancel_rounded,
                                    size: 18,
                                  ),
                                  text: widget.disabled
                                      ? "Enable".tl
                                      : "Disable".tl,
                                  onClick: () =>
                                      widget.onToggleDisabled(source),
                                ),
                                if (widget.index != 0)
                                  MenuEntry(
                                    icon: const KcIcon(
                                      Symbols.vertical_align_top_rounded,
                                      size: 18,
                                    ),
                                    text: "Pin to top".tl,
                                    onClick: () => widget.pinToTop(source),
                                  ),
                                  MenuEntry(
                                    icon: const KcIcon(
                                      Symbols.swap_horiz_rounded,
                                      size: 18,
                                    ),
                                    text: "Batch migrate favorites".tl,
                                    onClick: () {
                                      context.to(
                                        () => BatchMigrateSourcePage(
                                          sourceKey: source.key,
                                          sourceName: source.name,
                                        ),
                                      );
                                    },
                                  ),
                                MenuEntry.divider(),
                                MenuEntry(
                                  icon: KcIcon(
                                    Symbols.delete_rounded,
                                    size: 18,
                                    color: cs.error,
                                  ),
                                  text: "Delete".tl,
                                  color: cs.error,
                                  onClick: () => widget.delete(source),
                                ),
                              ],
                              title: source.name,
                            );
                          },
                        ),
                      ),
                  ],
                ),
                _buildStatusRow(),
                if (_expanded && _hasDetailContent)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(left: kcSpaceSm),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: accent.withValues(alpha: 0.35),
                          width: 2,
                        ),
                        top: BorderSide(
                          color: cs.outlineVariant,
                          width: kcHairline,
                        ),
                      ),
                    ),
                    child: Column(
                      children: [
                        ..._buildPageToggles(),
                        ...buildSourceSettings(),
                        ..._buildAccount(),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 信息行 + 动作行。
  ///
  /// 信息行全是设置页「当前值」那种小胶囊（8dp 圆角、极淡底、12sp 灰字，
  /// 无描边无阴影）—— 原来五颗 999 胶囊并排，每一颗都长得像按钮，读的人
  /// 分不清哪行是情报、哪行能点。动作行只有「更新 / 测试 / 启用」三颗，
  /// 质感同样是设置页的小按钮：低对比薄底，有更新时「更新」才染强调色。
  Widget _buildStatusRow() {
    final enabledExplore = List<String>.from(
      appdata.settings['explore_pages'] ?? [],
    );
    final enabledCategory = List<String>.from(
      appdata.settings['categories'] ?? [],
    );
    final expTotal = source.explorePages.length;
    final expOn = source.explorePages
        .where((e) => enabledExplore.contains(e.title))
        .length;
    final catTotal = source.categoryData != null ? 1 : 0;
    final catOn =
        (source.categoryData != null &&
            enabledCategory.contains(source.categoryData!.key))
        ? 1
        : 0;
    final health = widget.health;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 卡片里所有信息都是同一枚小胶囊：同高、同圆角、同字号。
    Widget metaBadge(String text, {Color? bg, Color? fg, bool dim = false}) {
      final chip = Container(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm, vertical: 3),
        decoration: BoxDecoration(
          color:
              bg ??
              (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : cs.onSurface.withValues(alpha: 0.045)),
          borderRadius: BorderRadius.circular(kcRadius8),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: kcCaption,
            height: 1.3,
            fontWeight: FontWeight.w500,
            color: fg ?? cs.onSurfaceVariant,
          ),
        ),
      );
      return dim ? Opacity(opacity: 0.6, child: chip) : chip;
    }

    // 状态色也走「薄染底 + 同色文字」，和设置页强调色胶囊同一档对比度，
    // 不再用 M3 的 errorContainer 大色块。
    Widget statusChip(String text, Color color) => metaBadge(
      text,
      bg: color.withValues(alpha: isDark ? 0.18 : 0.11),
      fg: color,
    );

    // Tapping a summary badge no longer toggles everything at once (one stray
    // tap used to switch off a whole source) — it opens the card, where each
    // entry has its own switch and the "all" buttons live.
    Widget toggleBadge(String text, bool enabled, VoidCallback onTap) {
      return Tooltip(
        message: "Tap to expand and enable pages one by one".tl,
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.48,
              // 能力计数是中性摘要，统一用中性灰胶囊 + 深色字，不再与「需登录」
              // 等告警态浅红底撞色，把红色焦点留给开关 ON 与真正的异常提示。
              child: metaBadge(
                text,
                fg: enabled ? cs.onSurface : null,
              ),
            ),
          ),
        ),
      );
    }

    final detail = widget.healthDetail;

    Widget healthBadge() {
      if (health == 'testing') {
        return const KcInlineSpinner(size: 12);
      }
      if (health == 'ok') {
        return statusChip("Reachable".tl, kcStatusColor(context, ok: true));
      }
      if (health == 'proxy') {
        return statusChip("Proxy required".tl, cs.error);
      }
      if (health == 'timeout') {
        return statusChip("Timeout".tl, kcStatusColor(context, ok: false));
      }
      if (health == 'http') {
        final label = detail.isNotEmpty
            ? "HTTP @code".tlParams({"code": detail})
            : "HTTP Error".tl;
        return statusChip(label, kcStatusColor(context, ok: false));
      }
      // 未测试('') → 「未测试」，与已测试但失败的「未连通」区分，
      // 否则卡片显示「未连通」而「未连通」筛选却查不到（health 为空）。
      if (health.isEmpty) {
        return metaBadge("Not tested".tl, dim: true);
      }
      // 已测试但不可达('fail') → 未连通
      return statusChip("Unreachable".tl, cs.error);
    }

    final capabilityChips = <Widget>[
      if (expTotal > 0)
        toggleBadge("${"Explore".tl} $expOn/$expTotal", expOn > 0, _expandCard),
      if (catTotal > 0)
        toggleBadge(
          "${"Categories".tl} $catOn/$catTotal",
          catOn > 0,
          _expandCard,
        ),
      if (source.searchPageData != null)
        metaBadge("Search".tl),
      if (appdata.settings['sourceDownloadThreads'] is Map &&
          (appdata.settings['sourceDownloadThreads'] as Map)[source.key] is num)
        metaBadge(
          "${((appdata.settings['sourceDownloadThreads'] as Map)[source.key] as num).toInt()} ${"Threads".tl}",
        ),
      metaBadge(SourceRepositories.instance.originLabel(source.key), dim: true),
    ];

    final actions = <Widget>[];
    if (!widget.selecting) {
      final newVersion = ComicSourceManager().availableUpdates[source.key];
      final hasUpdate =
          newVersion != null && compareSemVer(newVersion, source.version);
      actions.addAll([
        _actionChip(
          icon: Symbols.link_rounded,
          label: "Test".tl,
          onTap: () => widget.onTest(source),
        ),
        _actionChip(
          icon: Symbols.refresh_rounded,
          label: _updating
              ? "Updating…".tl
              : (hasUpdate
                    ? "Update to @v".tlParams({"v": newVersion})
                    : "Update".tl),
          onTap: () => _updateSource(),
          primary: hasUpdate,
        ),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, 0, kcSpaceLg, kcSpaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: kcSpace6,
            runSpacing: kcSpace6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: capabilityChips,
          ),
          const SizedBox(height: 10),
          Divider(
            height: 1,
            thickness: kcHairline,
            color: kcTonalBorder(context),
          ),
          const SizedBox(height: kcSpaceSm),
          Row(
            children: [
              healthBadge(),
              const Spacer(),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: kcSpaceSm),
                actions[i],
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// 行内动作钮，质感对齐设置页里的小控件（当前值胶囊 / 选中卡）：
  /// 8dp 小圆角、低对比薄底、无描边、无阴影。原来的胶囊是 999 圆角 + 实心
  /// 品牌红 + 灰描边，一颗钮就比整张卡还抢眼，和设置页那种「安静」不搭。
  ///
  /// 只有 primary（有更新时的「更新」）用强调色薄染 + 强调色文字，
  /// 其余走中性薄底，三颗并排也不会互相打架。
  Widget _actionChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool primary = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = kcBrandAdaptive(context);
    final background = primary
        ? accent.withValues(alpha: isDark ? 0.18 : 0.10)
        : (isDark
              ? Colors.white.withValues(alpha: 0.06)
              : scheme.onSurface.withValues(alpha: 0.045));
    final foreground = primary ? accent : scheme.onSurfaceVariant;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(kcRadius8),
        splashFactory: NoSplash.splashFactory,
        highlightColor: scheme.onSurface.withValues(alpha: 0.05),
        child: Container(
          constraints: const BoxConstraints(minHeight: 30),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: kcSpaceXs),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(kcRadius8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KcIcon(icon, size: 14, color: foreground),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: kcBody,
                  height: 1.2,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _expandCard() => setState(() => _expanded = true);

  /// Per-entry switches for everything this source can contribute to the app:
  /// its explore (discover) tabs, its category tab, its network favorites and
  /// its search. Each row maps 1:1 onto an entry of the corresponding global
  /// setting list, so a single busy tab can be parked without losing the rest.
  Iterable<Widget> _buildPageToggles() sync* {
    yield* _pageGroup(
      "Explore Pages",
      "explore_pages",
      Symbols.explore_rounded,
      [
        for (final p in source.explorePages)
          (value: p.title, label: p.title.ts(source.key)),
      ],
    );
    if (source.categoryData != null) {
      yield* _pageGroup(
        "Category Pages",
        "categories",
        Symbols.grid_view_rounded,
        [(value: source.categoryData!.key, label: source.categoryData!.title)],
      );
    }
    if (source.favoriteData != null) {
      yield* _pageGroup(
        "Network Favorite Pages",
        "favorites",
        Symbols.favorite_rounded,
        [(value: source.favoriteData!.key, label: source.favoriteData!.title)],
      );
    }
    if (source.searchPageData != null) {
      yield* _pageGroup(
        "Search Sources",
        "searchSources",
        Symbols.search_rounded,
        [(value: source.key, label: source.name)],
      );
    }
  }

  /// Renders one group of per-entry switches plus an all on/off shortcut.
  Iterable<Widget> _pageGroup(
    String title,
    String settingKey,
    IconData icon,
    List<({String value, String label})> entries,
  ) sync* {
    // 没有条目就整组不渲染：否则会画出一个「Explore Pages 0/0」标题加一颗
    // 点了没有任何效果的 Disable all（entries 为空时 _setGroupEnabled 是空操作，
    // 而 allOn 恒真还会把它显示成「Disable all」）。
    if (entries.isEmpty) return;
    final scheme = Theme.of(context).colorScheme;
    final current = List<String>.from(appdata.settings[settingKey] ?? []);
    final onCount = entries.where((e) => current.contains(e.value)).length;
    final allOn = onCount == entries.length;

    final sorted = [...entries]
      ..sort((a, b) {
        final onA = current.contains(a.value) ? 0 : 1;
        final onB = current.contains(b.value) ? 0 : 1;
        return onA != onB ? onA - onB : a.label.compareTo(b.label);
      });

    yield Padding(
      padding: const EdgeInsets.only(left: kcSpaceLg, right: kcSpaceSm, top: kcSpaceXs),
      child: Row(
        children: [
          KcIcon(icon, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(
            "${title.tl} $onCount/${entries.length}",
            style: TextStyle(
              fontSize: kcBody,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          Button.text(
            onPressed: () => _setGroupEnabled(settingKey, [
              for (final e in entries) e.value,
            ], !allOn),
            child: Text(
              (allOn ? "Disable all" : "Enable all").tl,
              style: const TextStyle(fontSize: kcBody),
            ),
          ),
        ],
      ),
    );

    for (final entry in sorted) {
      final on = current.contains(entry.value);
      yield KcListTile(
        contentPadding: const EdgeInsets.only(left: 20, right: kcSpaceSm),
        // 整行可点：这些行的唯一用途就是切换这一项，只有开关本体能点会让人
        // 点三四次都点不动（尤其左手单持时开关正好在屏幕最右侧）。
        // Switch 自带手势优先，点开关不会触发两次。
        onTap: () => _setGroupEnabled(settingKey, [entry.value], !on),
        title: Text(
          entry.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: kcFont15,
            color: on ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
        trailing: KcSwitch(
          value: on,
          semanticLabel: entry.label,
          onChanged: (v) => _setGroupEnabled(settingKey, [entry.value], v),
        ),
      );
    }
  }

  /// Adds/removes [values] from [settingKey] and persists the result.
  void _setGroupEnabled(String settingKey, List<String> values, bool enabled) {
    final list = List<String>.from(appdata.settings[settingKey] ?? []);
    if (enabled) {
      for (final v in values) {
        if (!list.contains(v)) list.add(v);
      }
    } else {
      list.removeWhere(values.contains);
    }
    appdata.settings[settingKey] = list;
    appdata.saveData();
    setState(() {});
  }

  Iterable<Widget> buildSourceSettings() sync* {
    // Try to get dynamic settings first (for getters), fall back to cached settings
    var settingsMap = source.getSettingsDynamic() ?? source.settings;

    if (settingsMap == null) {
      return;
    } else if (source.data['settings'] == null) {
      source.data['settings'] = {};
    }
    for (var item in settingsMap.entries) {
      var key = item.key;
      String type = item.value['type'];
      try {
        if (type == "select") {
          var current = source.data['settings'][key];
          if (current == null) {
            var d = item.value['default'];
            for (var option in item.value['options']) {
              if (option['value'] == d) {
                current = option['text'] ?? option['value'];
                break;
              }
            }
          } else {
            current =
                (item.value['options'] as List? ?? const []).firstWhere(
                  (e) => e['value'] == current,
                  orElse: () => <String, dynamic>{},
                )['text'] ??
                current;
          }
          yield KcListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Select(
              current: (current as String).ts(source.key),
              values: (item.value['options'] as List? ?? const [])
                  .map<String>(
                    (e) => ((e['text'] ?? e['value'] ?? '') as String).ts(
                      source.key,
                    ),
                  )
                  .toList(),
              onTap: (i) {
                source.data['settings'][key] =
                    item.value['options'][i]['value'];
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "switch") {
          var current = source.data['settings'][key] ?? item.value['default'];
          yield KcListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: KcSwitch(
              value: current == true,
              semanticLabel: (item.value['title'] as String).ts(source.key),
              onChanged: (v) {
                source.data['settings'][key] = v;
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "input") {
          var current =
              source.data['settings'][key] ?? item.value['default'] ?? '';
          yield KcListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            subtitle: Text(
              current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: "Edit".tl,
              icon: KcIcon(Symbols.edit_rounded, size: 18),
              onPressed: () {
                showInputDialog(
                  context: context,
                  title: (item.value['title'] as String).ts(source.key),
                  initialValue: current,
                  inputValidator: item.value['validator'] == null
                      ? null
                      : RegExp(item.value['validator']),
                  onConfirm: (value) {
                    source.data['settings'][key] = value;
                    source.saveData();
                    setState(() {});
                    return null;
                  },
                );
              },
            ),
          );
        } else if (type == "callback") {
          yield _CallbackSetting(setting: item, sourceKey: source.key);
        }
      } catch (e, s) {
        Log.error("ComicSourcePage", "Failed to build a setting\n$e\n$s");
      }
    }
  }

  final _reLogin = <String, bool>{};

  Iterable<Widget> _buildAccount() sync* {
    if (source.account == null) return;
    final bool logged = source.isLogged;
    if (!logged) {
      yield KcListTile(
        title: Text("Log in".tl),
        trailing: KcIcon(Symbols.chevron_right_rounded, size: 18),
        onTap: () async {
          await context.to(
            () => _LoginPage(config: source.account!, source: source),
          );
          source.saveData();
          if (!mounted) return;
          setState(() {});
        },
      );
    }
    if (logged) {
      for (var item in source.account!.infoItems) {
        if (item.builder != null) {
          yield item.builder!(context);
        } else {
          yield KcListTile(
            title: Text(item.title.tl),
            subtitle: item.data == null ? null : Text(item.data!()),
            onTap: item.onTap,
          );
        }
      }
      if (source.data["account"] is List) {
        bool loading = _reLogin[source.key] == true;
        yield KcListTile(
          title: Text("Re-login".tl),
          subtitle: Text("Click if login expired".tl),
          onTap: () async {
            if (source.data["account"] == null) {
              context.showMessage(message: "No data".tl);
              return;
            }
            setState(() {
              _reLogin[source.key] = true;
            });
            final List account = source.data["account"];
            if (source.account == null) {
              context.showMessage(message: "Login not supported".tl);
              setState(() {
                _reLogin[source.key] = false;
              });
              return;
            }
            // account 可能是旧版本数据 / 从别的客户端同步来的短列表，
            // account[1] 会直接 RangeError；login 抛异常时也没有 finally，
            // spinner 会永远转下去。统一兜在 try/finally 里。
            try {
              if (account.length < 2) {
                context.showMessage(message: "Please login again".tl);
                return;
              }
              final res = await source.account!.login!(account[0], account[1]);
              if (!mounted) return;
              if (res.error) {
                context.showMessage(
                  message: friendlySourceError(res.errorMessage),
                );
              } else {
                context.showMessage(message: "Success".tl);
              }
            } catch (e, s) {
              Log.error("Re-login", e, s);
              if (mounted) {
                context.showMessage(message: friendlyError(e));
              }
            } finally {
              if (mounted) {
                setState(() {
                  _reLogin[source.key] = false;
                });
              }
            }
          },
          trailing: loading
              ? const KcInlineSpinner(size: 20)
              : KcIcon(Symbols.refresh_rounded, size: 18),
        );
      }
      yield KcListTile(
        title: Text("Log out".tl),
        showDivider: false,
        onTap: () {
          source.data["account"] = null;
          source.account?.logout();
          source.saveData();
          ComicSourceManager().notifyStateChange();
          setState(() {});
        },
        trailing: KcIcon(Symbols.logout_rounded, size: 18),
      );
    }
  }
}
