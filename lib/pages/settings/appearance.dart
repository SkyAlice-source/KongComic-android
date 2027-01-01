part of 'settings_page.dart';

/// 外观：三段整齐的 Clash 纯白 22dp 大圆角卡片
/// 1. 主题模式卡（4 张 Clash 质感缩略预览）
/// 2. 强调色主题卡（墨黑 / 朱砂，两张带色板的可选卡；默认墨黑）
/// 3. 显示细节卡（主页样式 + 阅读器始终深色背景 + 封面网格密度）
class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  String get _mode => appdata.settings['theme_mode'] as String? ?? 'system';

  /// 强调色主题：'brand'（朱砂，即原品牌红）/ 'ink'（墨黑）。
  /// 默认墨黑（与 appdata 默认值一致）。
  String get _accentTheme =>
      appdata.settings['accentTheme'] as String? ?? 'ink';

  String get _homeStyle => appdata.settings['homeStyle'] as String? ?? 'bento';

  bool get _readerAlwaysDark => appdata.settings['readerAlwaysDark'] == true;

  double get _tileScale {
    final raw = appdata.settings['comicTileScale'];
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw') ?? 1.0;
  }

  /// 深色与 AMOLED 的实际底色（与 main.dart 的 getTheme 保持一致）。
  static const _darkBg = kcDarkBackground;
  static const _amoledBg = kcAmoledBackground;
  static const _darkFg = kcDarkForeground;

  void _write(String key, dynamic value, {bool rebuildApp = true}) {
    if (appdata.settings[key] == value) return;
    HapticFeedback.selectionClick();
    setState(() => appdata.settings[key] = value);
    appdata.saveData();
    if (rebuildApp) {
      App.forceRebuild();
    }
  }

  Widget _clashCard({required Widget child}) {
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
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Appearance".tl)),
        _SettingPartTitle(
          title: "Theme Mode".tl,
          icon: const KcIcon(Symbols.contrast_rounded, size: 20),
        ),
        SliverToBoxAdapter(
          child: _clashCard(
            child: Padding(
              padding: const EdgeInsets.all(kcSpaceMd),
              child: Row(
                spacing: kcSpaceSm,
                children: [
                  for (final mode in const ["system", "light", "dark", "amoled"])
                    Expanded(child: _buildModeCard(mode)),
                ],
              ),
            ),
          ),
        ),
        _SettingPartTitle(
          title: "Accent Theme".tl,
          icon: const KcIcon(Symbols.palette_rounded, size: 20),
        ),
        SliverToBoxAdapter(
          child: _clashCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceMd,
                kcSpaceMd,
                kcSpaceMd,
                kcSpaceMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    spacing: kcSpaceSm,
                    children: [
                      Expanded(
                        child: _buildAccentThemeCard(
                          value: 'brand',
                          title: "Vermilion".tl,
                          subtitle:
                              "Coral accent for buttons, favorites and highlights."
                                  .tl,
                          icon: Symbols.local_fire_department_rounded,
                          swatch: kcBrandColor,
                        ),
                      ),
                      Expanded(
                        child: _buildAccentThemeCard(
                          value: 'ink',
                          title: "Ink Black".tl,
                          subtitle:
                              "Monochrome accents: black on light, white on dark."
                                  .tl,
                          icon: Symbols.contrast_rounded,
                          swatch: cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: kcSpaceMd),
                  Row(
                    children: [
                      KcIcon(
                        Symbols.info_rounded,
                        size: 14,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.65),
                      ),
                      const SizedBox(width: kcSpace6),
                      Expanded(
                        child: Text(
                          "Applies to light and dark. AMOLED is always grayscale."
                              .tl,
                          style: TextStyle(
                            fontSize: kcCaption,
                            height: 1.35,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        _SettingPartTitle(
          title: "Display details".tl,
          icon: const KcIcon(Symbols.tune_rounded, size: 20),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: kcSpaceLg),
            child: _clashCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. 阅读器始终深色背景
                  InkWell(
                    onTap: () => _write(
                      'readerAlwaysDark',
                      !_readerAlwaysDark,
                      rebuildApp: false,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceLg,
                        vertical: kcSpaceMd,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Always dark reader background".tl,
                                  style: TextStyle(
                                    fontSize: kcBody,
                                    fontWeight: FontWeight.w500,
                                    color: cs.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  "Keep reader canvas pure black even in light mode"
                                      .tl,
                                  style: TextStyle(
                                    fontSize: kcCaption,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: kcSpaceSm),
                          KcSwitch(
                            value: _readerAlwaysDark,
                            semanticLabel: "Always dark reader background".tl,
                            onChanged: (v) => _write(
                              'readerAlwaysDark',
                              v,
                              rebuildApp: false,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const KcRowDivider(),
                  // 2. 封面网格密度（快捷 3 档联动 comicTileScale）
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: kcSpaceLg,
                      vertical: kcSpaceMd,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Cover grid density".tl,
                          style: TextStyle(
                            fontSize: kcBody,
                            fontWeight: FontWeight.w500,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: kcSpaceSm),
                        Row(
                          spacing: kcSpaceSm,
                          children: [
                            _buildDensityChip("Compact".tl, 0.85),
                            _buildDensityChip("Standard".tl, 1.0),
                            _buildDensityChip("Large".tl, 1.15),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const KcRowDivider(),
                  // 3. 主页样式（仪表盘 / 经典）
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: kcSpaceLg,
                      vertical: kcSpaceMd,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Home Style".tl,
                          style: TextStyle(
                            fontSize: kcBody,
                            fontWeight: FontWeight.w500,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: kcSpaceSm),
                        Row(
                          spacing: kcSpaceSm,
                          children: [
                            Expanded(
                              child: _buildHomeStyleCard(
                                value: 'bento',
                                title: "Dashboard".tl,
                                subtitle: "Bento cards & quick resume".tl,
                                icon: Symbols.dashboard_rounded,
                              ),
                            ),
                            Expanded(
                              child: _buildHomeStyleCard(
                                value: 'classic',
                                title: "Classic".tl,
                                subtitle: "Original full-width layout".tl,
                                icon: Symbols.home_rounded,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDensityChip(String label, double targetScale) {
    final cs = Theme.of(context).colorScheme;
    final selected = (_tileScale - targetScale).abs() < 0.08;
    return Expanded(
      child: KcPressScale(
        pressedScale: 0.96,
        child: Material(
          color: selected ? cs.onSurface : cs.surface,
          shape: StadiumBorder(
            side: selected
                ? BorderSide.none
                : BorderSide(color: kcTonalBorder(context), width: kcHairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _write('comicTileScale', targetScale, rebuildApp: false),
            child: Container(
              height: 34,
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: kcCaption,
                  fontWeight: FontWeight.w600,
                  color: selected ? cs.surface : cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeStyleCard({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = _homeStyle == value;
    final cs = Theme.of(context).colorScheme;
    final borderAccent = kcBrandAdaptive(context);
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: KcPressScale(
        pressedScale: 0.97,
        child: Material(
          color: cs.surface,
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _write('homeStyle', value),
            child: AnimatedContainer(
              duration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(kcSpaceMd),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kcRadius16),
                border: Border.all(
                  color: selected ? borderAccent : Colors.transparent,
                  width: selected ? 1.5 : kcHairline,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      KcIcon(
                        icon,
                        size: 18,
                        color: selected
                            ? kcBrandAdaptive(context)
                            : cs.onSurfaceVariant,
                        filled: selected,
                      ),
                      const SizedBox(width: kcSpaceSm),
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
                    ],
                  ),
                  const SizedBox(height: kcSpaceXs),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcCaption,
                      color: cs.onSurfaceVariant,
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

  Widget _buildModeCard(String mode) {
    final selected = _mode == mode;
    final cs = Theme.of(context).colorScheme;
    // AMOLED 下 kcAccentColor 为深灰 surfaceContainerHigh，与预览暗卡几乎同色；
    // 边框改用 kcBrandAdaptive（AMOLED 为亮灰 primary，深/浅色为品牌红），选中态清晰可辨。
    final borderAccent = kcBrandAdaptive(context);

    return Semantics(
      button: true,
      selected: selected,
      label: _modeLabel(mode),
      child: KcPressScale(
        pressedScale: 0.96,
        child: InkWell(
          borderRadius: BorderRadius.circular(kcCardRadius),
          onTap: () => _write('theme_mode', mode),
          child: AnimatedContainer(
            duration: kcReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            padding: const EdgeInsets.all(kcSpaceXs),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kcCardRadius),
              color: selected
                  ? borderAccent.withValues(alpha: 0.08)
                  : cs.surface,
              border: Border.all(
                color: selected ? borderAccent : Colors.transparent,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(kcRadius8),
                  child: AspectRatio(
                    aspectRatio: 1.15,
                    child: _buildPreview(mode),
                  ),
                ),
                const SizedBox(height: kcSpace6),
                Text(
                  _modeLabel(mode),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? cs.onSurface
                        : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _modeLabel(String mode) => switch (mode) {
    "light" => "Light".tl,
    "dark" => "Dark".tl,
    "amoled" => "AMOLED".tl,
    _ => "System".tl,
  };

  /// Clash 质感缩略预览：浅色呈现「冷灰画布 + 纯白卡片 + 实心强调色条」，
  /// 深色呈现「暖近黑 + 抬升暗卡 + 珊瑚红」，AMOLED 呈现「纯黑 + 灰阶卡 + 亮灰条」；
  /// 墨黑主题下强调条换成近黑（浅色）/ 近白（深色），深色画布换中性冷灰。
  Widget _buildPreview(String mode) {
    final ink = _accentTheme == 'ink';
    final lightAccent = ink ? kcInkLightAccent : kcBrandColor;
    final darkBg = ink ? kcInkDarkBackground : _darkBg;
    final darkCard = ink ? kcInkDarkSurfaceContainer : kcReaderHudBg;
    final darkAccent = ink ? kcInkDarkAccent : kcBrandColorOnDark;

    switch (mode) {
      case "light":
        return _previewPane(kcLightCanvas, Colors.white, kcShadowInk, lightAccent);
      case "dark":
        return _previewPane(darkBg, darkCard, _darkFg, darkAccent);
      case "amoled":
        return _previewPane(
          _amoledBg,
          kcReaderHudBg,
          _darkFg,
          kcLightContainerHigh,
        );
      default:
        return Row(
          children: [
            Expanded(
              child: _previewPane(
                kcLightCanvas,
                Colors.white,
                kcShadowInk,
                lightAccent,
              ),
            ),
            Expanded(
              child: _previewPane(darkBg, darkCard, _darkFg, darkAccent),
            ),
          ],
        );
    }
  }

  Widget _previewPane(Color bg, Color card, Color fg, Color accent) {
    return Container(
      color: bg,
      padding: const EdgeInsets.all(kcSpaceXs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(kcSpaceXs),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(kcRadius4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: 0.55,
                  child: Container(
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(kcRadius3),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                FractionallySizedBox(
                  widthFactor: 0.9,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(kcRadius3),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          FractionallySizedBox(
            widthFactor: 0.55,
            child: Container(
              height: 5,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(kcPillRadius),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 强调色主题卡：色板圆点 + 图标 + 标题/说明，选中时品牌色描边 + 勾。
  /// 与「主页样式」卡同一套语言（圆角 16 + 发丝描边 + AnimatedContainer）。
  Widget _buildAccentThemeCard({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color swatch,
  }) {
    final selected = _accentTheme == value;
    final cs = Theme.of(context).colorScheme;
    final borderAccent = kcBrandAdaptive(context);
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: KcPressScale(
        pressedScale: 0.97,
        child: Material(
          color: cs.surface,
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _write('accentTheme', value),
            child: AnimatedContainer(
              duration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(kcSpaceMd),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kcRadius16),
                border: Border.all(
                  color: selected ? borderAccent : kcTonalBorder(context),
                  width: selected ? 1.5 : kcHairline,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: swatch,
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.45),
                            width: kcHairline,
                          ),
                        ),
                        child: KcIcon(
                          icon,
                          size: 15,
                          color: swatch.computeLuminance() > 0.5
                              ? Colors.black
                              : Colors.white,
                        ),
                      ),
                      const Spacer(),
                      if (selected)
                        KcIcon(
                          Symbols.check_circle_rounded,
                          size: 18,
                          color: borderAccent,
                          filled: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: kcSpaceSm),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: kcSpaceXs),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcCaption,
                      height: 1.35,
                      color: cs.onSurfaceVariant,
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
}
