part of 'settings_page.dart';

/// 外观：三段整齐的 Clash 纯白 22dp 大圆角卡片
/// 1. 主题模式卡（4 张 Clash 质感缩略预览）
/// 2. 主题颜色卡（4×2 均分网格 + 双环选中态 + 深色/AMOLED 置灰禁用态）
/// 3. 显示细节卡（主页样式 + 阅读器始终深色背景 + 封面网格密度）
class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  String get _mode => appdata.settings['theme_mode'] as String? ?? 'system';

  String get _color => appdata.settings['color'] as String? ?? 'system';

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paletteEntries = kcThemePalettes.entries.toList();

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
          title: "Theme Color".tl,
          icon: const KcIcon(Symbols.palette_rounded, size: 20),
        ),
        SliverToBoxAdapter(
          child: _clashCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceMd,
                kcSpaceLg,
                kcSpaceMd,
                kcSpaceMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 深色 / AMOLED 下主题色不生效，轻度置灰 + 禁用点击避免误解
                  IgnorePointer(
                    ignoring: isDark,
                    child: AnimatedOpacity(
                      duration: kcReduceMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      opacity: isDark ? 0.42 : 1.0,
                      child: Column(
                        children: [
                          for (var row = 0; row < paletteEntries.length; row += 4)
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: row + 4 < paletteEntries.length
                                    ? kcSpaceMd
                                    : 0,
                              ),
                              child: Row(
                                children: [
                                  for (var col = 0; col < 4; col++)
                                    Expanded(
                                      child: row + col < paletteEntries.length
                                          ? _buildColorDot(
                                              paletteEntries[row + col].key,
                                              paletteEntries[row + col].value.$1,
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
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
                          "Applies to light appearance. Dark always uses brand red, AMOLED is pure grayscale."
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

  /// Clash 质感缩略预览：浅色呈现「冷灰画布 + 纯白卡片 + 实心主题色条」，
  /// 深色呈现「暖近黑 + 抬升暗卡 + 珊瑚红」，AMOLED 呈现「纯黑 + 灰阶卡 + 亮灰条」。
  Widget _buildPreview(String mode) {
    final picked = (kcThemePalettes[_color] ?? kcThemePalettes['system']!).$1;

    switch (mode) {
      case "light":
        return _previewPane(
          kcLightCanvas,
          Colors.white,
          kcShadowInk,
          picked,
        );
      case "dark":
        return _previewPane(
          _darkBg,
          kcReaderHudBg,
          _darkFg,
          kcBrandColorOnDark,
        );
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
                picked,
              ),
            ),
            Expanded(
              child: _previewPane(
                _darkBg,
                kcReaderHudBg,
                _darkFg,
                kcBrandColorOnDark,
              ),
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

  /// 主题色点：选中时用「纯白内环 + 主题色外环」双环 + 对勾，去掉生硬黑框。
  Widget _buildColorDot(String key, Color swatch) {
    final selected = _color == key;
    final cs = Theme.of(context).colorScheme;
    final check = swatch.computeLuminance() > 0.65 ? Colors.black : Colors.white;

    return Semantics(
      button: true,
      selected: selected,
      label: _colorLabel(key),
      child: KcPressScale(
        pressedScale: 0.92,
        child: InkWell(
          borderRadius: BorderRadius.circular(kcRadius16),
          onTap: () => _write('color', key),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: kcSpaceXs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  width: 44,
                  height: 44,
                  padding: EdgeInsets.all(selected ? 3 : 0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: selected
                        ? Border.all(color: swatch, width: 2.2)
                        : Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.45),
                            width: kcHairline,
                          ),
                  ),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: swatch,
                    ),
                    child: selected
                        ? KcIcon(
                            Symbols.check_rounded,
                            size: 18,
                            color: check,
                            weight: 600,
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: kcSpace6),
                Text(
                  _colorLabel(key),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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

  String _colorLabel(String key) => switch (key) {
    "red" => "Red".tl,
    "pink" => "Pink".tl,
    "purple" => "Purple".tl,
    "green" => "Green".tl,
    "blue" => "Blue".tl,
    "yellow" => "Yellow".tl,
    "cyan" => "Cyan".tl,
    _ => "Default".tl,
  };
}
