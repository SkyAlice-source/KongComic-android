part of 'settings_page.dart';

/// 设置搜索跳转后的定位高亮作用域：命中 [highlightTitle] 的设置行自动滚入视野并柔和闪烁。
class _SettingHighlightScope extends InheritedWidget {
  const _SettingHighlightScope({
    required this.highlightTitle,
    required super.child,
  });

  final String? highlightTitle;

  static String? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SettingHighlightScope>()?.highlightTitle;

  @override
  bool updateShouldNotify(covariant _SettingHighlightScope oldWidget) =>
      oldWidget.highlightTitle != highlightTitle;
}

class _SettingHighlightBox extends StatefulWidget {
  const _SettingHighlightBox({
    required this.matchText,
    required this.borderRadius,
    required this.child,
  });

  final String? matchText;
  final double borderRadius;
  final Widget child;

  @override
  State<_SettingHighlightBox> createState() => _SettingHighlightBoxState();
}

class _SettingHighlightBoxState extends State<_SettingHighlightBox> {
  bool _highlighted = false;
  bool _didTrigger = false;

  void _checkHighlight(BuildContext context) {
    if (_didTrigger) return;
    final target = _SettingHighlightScope.of(context);
    final label = widget.matchText;
    if (target == null || label == null || target.isEmpty) return;
    if (label.toLowerCase() == target.toLowerCase() ||
        label.toLowerCase().contains(target.toLowerCase())) {
      _didTrigger = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(
          context,
          duration: kcReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: 0.28,
        );
        setState(() => _highlighted = true);
        Future.delayed(const Duration(milliseconds: 1600), () {
          if (mounted) setState(() => _highlighted = false);
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _checkHighlight(context);
    return AnimatedContainer(
      duration: kcReduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: _highlighted
              ? kcAccentColor(context).withValues(alpha: 0.65)
              : Colors.transparent,
          width: 1.5,
        ),
        boxShadow: kcClashChipShadow(context),
      ),
      child: widget.child,
    );
  }
}

String? _extractTitleText(Widget title) {
  if (title is Text) return title.data;
  if (title is Row) {
    for (final c in title.children) {
      if (c is Text && c.data != null) return c.data;
      if (c is Flexible && c.child is Text) return (c.child as Text).data;
      if (c is Expanded && c.child is Text) return (c.child as Text).data;
    }
  }
  return null;
}

// ════════════════════════════════════════════════════════════════════
// 设置页统一视觉元件（2026-10-19 重做）
//
// 旧版直接堆 ListTile + Material 默认 Switch：
//   · 每行 48~56dp 全靠留白分隔，行与行之间没有结构线，长列表显得松散；
//   · 默认开关 52×32，在 14sp 正文旁边偏笨重，开态还是高饱和的 Material
//     主色块，和 App 里其它「大圆角 + 克制用色」的卡片不在一个语汇；
//   · 默认滑块 8dp 粗轨 + 大圆点，数值只是一个裸数字，读起来像调试界面。
//
// 这里把行/开关/滑块/选择器收口成一套元件，各设置页只管往里塞内容：
//   _KcSettingTile   统一行基座（标题 / 副标题 / 右侧值 / trailing / 底部细线）
//   KcSwitch        44×26 胶囊开关，主色轨道 + 中性灰关态
//   _KcChevron       弱化的 18dp 箭头（右 / 下）
//   _KcValuePill     数值气泡（滑块右侧的「1」「80%」）
//   _kcSliderTheme   细轨 + 小圆点的滑块主题
// ════════════════════════════════════════════════════════════════════

// 行内容的左右内缩统一走全库唯一令牌 kcRowInsetH（components/list_tile.dart）。
// 此前这里另有一份 `kcRowInsetH = 20`，与 KcSectionHeader 重复定义，
// 分类/发现/设置三页因此出现 16 / 20 / 28 三套栅格。

/// 读一个设置项的生效值，按「漫画级 → 设备级 → 全局」三级作用域解析。
///
/// `comicId` 和 `comicSource` 是两个独立的可空参数，组件本身没有把二者绑定，
/// 以前直接 `widget.comicSource!`：只传 comicId 不传 source 就是空断言崩溃。
/// 这里统一按「两个都给了才算漫画级」处理，缺一个就退回设备/全局。
dynamic _readScopedSetting(
  String key, {
  required String? comicId,
  required String? comicSource,
  required bool useDeviceSettings,
}) {
  if (comicId != null && comicSource != null) {
    return appdata.settings.getReaderSetting(comicId, comicSource, key);
  }
  if (useDeviceSettings) {
    return appdata.settings.getDeviceReaderSetting(key);
  }
  return appdata.settings[key];
}

/// [_readScopedSetting] 的写侧，作用域判定必须完全一致。
void _writeScopedSetting(
  String key,
  dynamic value, {
  required String? comicId,
  required String? comicSource,
  required bool useDeviceSettings,
}) {
  if (comicId != null && comicSource != null) {
    appdata.settings.setReaderSetting(comicId, comicSource, key, value);
  } else if (useDeviceSettings) {
    appdata.settings.setDeviceReaderSetting(key, value);
  } else {
    appdata.settings[key] = value;
  }
}

/// 弱化箭头：设置行里的箭头是「可以进去」的提示，不该和正文抢注意力，
/// 因此统一压低到 onSurfaceVariant 的 42%。
class _KcChevron extends StatelessWidget {
  const _KcChevron({this.down = false});

  final bool down;

  static const double _size = 18;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return KcIcon(down
          ? Symbols.keyboard_arrow_down_rounded
          : Symbols.chevron_right_rounded, size: _size, color: cs.onSurfaceVariant.withValues(alpha: 0.42));
  }
}

// 行与行之间的发丝线、行内当前值胶囊统一使用 components/list_tile.dart 的
// KcRowDivider / KcValueChip：此前这里各留了一份逐字相同的私有实现
// （_KcRowDivider / _KcValueChip），改一处漏一处的隐患，已合并。

/// 数值气泡：滑块右侧显示当前值。
class _KcValuePill extends StatelessWidget {
  const _KcValuePill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: isDark
            ? cs.surfaceContainerHighest
            : cs.surfaceContainerHighest.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(kcPillRadius),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: kcCaption,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: isDark ? cs.onSurface : cs.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// 设置行基座。
///
/// 所有设置项（开关 / 选择 / 跳转 / 回调 / 滑块）都由它排版，
/// 从而保证各页的标题基线、右侧控件位置、行高完全一致。
class _KcSettingTile extends StatelessWidget {
  const _KcSettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleMaxLines = 2,
    this.value,
    this.trailing,
    this.onTap,
    this.showDivider = true,
    this.compact = false,
  });

  /// 标题（允许传 Row，用于内嵌帮助按钮）。
  final Widget title;

  final String? subtitle;

  /// 副标题行数上限（路径、文件名这类长文本传 1 强制单行省略）。
  final int subtitleMaxLines;

  /// 右侧当前值（选择器）。系统字号很大时会自动折到标题下方。
  final String? value;

  final Widget? trailing;

  final VoidCallback? onTap;

  final bool showDivider;

  /// 紧凑模式：用于固定行高的网格（如 _MultiPagesFilter 的 52dp 行）。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 系统字号放大到 ≈1.35 倍以上时，标题 + 右侧值同排会互相挤压，
    // 退化成「标题 / 值」两行（与系统设置在大字号下的行为一致）。
    final stackValue =
        value != null && MediaQuery.textScalerOf(context).scale(kcBody) > 19;

    final titleStyle = TextStyle(
      fontSize: kcBody,
      height: 1.35,
      fontWeight: FontWeight.w500,
      // 纯黑底上纯白正文偏「硬」，压到 93% 更像纸面印刷的墨色。
      color: isDark ? cs.onSurface.withValues(alpha: 0.93) : cs.onSurface,
    );
    final captionStyle = TextStyle(
      fontSize: kcCaption,
      height: 1.35,
      color: cs.onSurfaceVariant.withValues(alpha: 0.8),
    );

    final tileContent = InkWell(
      onTap: onTap,
      // 整行是点击区：不用默认的圆形水波（大面积灰色水波在暗色下发脏），
      // 改成极淡的整行高亮，点按像是「纸面被压了一下」。
      splashFactory: NoSplash.splashFactory,
      highlightColor: isDark
          ? Colors.white.withValues(alpha: 0.035)
          : Colors.black.withValues(alpha: 0.025),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? kcRowInsetH : kcSpaceLg,
          // 56dp 行是「有右侧控件」的舒适高度；紧凑模式下行高交给外层网格。
          vertical: compact ? 6 : 12,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: compact ? 36 : 32),
          child: Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: titleStyle,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            subtitle!,
                            maxLines: subtitleMaxLines,
                            overflow: TextOverflow.ellipsis,
                            style: captionStyle,
                          ),
                        ),
                      if (stackValue)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            value!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: captionStyle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (value != null && !stackValue) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  // 值最多占屏幕的 42%，超长时省略，标题始终有位置。
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.42,
                  ),
                  child: KcValueChip(value!),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );

    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(color: Colors.transparent, child: tileContent),
          if (showDivider) const KcRowDivider(),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceXs, kcSpaceLg, kcSpaceXs),
      child: _SettingHighlightBox(
        matchText: _extractTitleText(title),
        borderRadius: kcRadius16,
        child: Material(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: tileContent,
        ),
      ),
    );
  }
}

/// 标题右侧的帮助按钮（原样式保留，仅把图标压成低对比灰）。
class _KcHelpButton extends StatelessWidget {
  const _KcHelpButton(this.help);

  final String help;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Button.icon(
      size: 18,
      icon: KcIcon(Symbols.help_rounded, size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.55)),
      onPressed: () {
        showDialog(
          context: context,
          builder: (context) {
            return ContentDialog(
              title: "Help".tl,
              content: Text(
                help,
              ).paddingHorizontal(16).fixWidth(double.infinity),
              actions: [
                Button.filled(onPressed: context.pop, child: Text("OK".tl)),
              ],
            );
          },
        );
      },
    );
  }
}

/// 细轨滑块主题：4dp 轨道、8dp 圆点、弱化的拖拽光晕。
///
/// 轨道/圆点走品牌强调色而不是 `cs.primary`：AMOLED 的灰阶 primary 会让滑块
/// 整条掉成灰色，和开关的红色也不在一个体系里。
SliderThemeData _kcSliderThemeData(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  final accent = kcAccentColor(context);
  return SliderThemeData(
    trackHeight: 4,
    activeTrackColor: accent,
    inactiveTrackColor: cs.surfaceContainerHighest,
    disabledActiveTrackColor: accent.withValues(alpha: 0.38),
    disabledInactiveTrackColor: cs.surfaceContainerHighest,
    thumbColor: accent,
    disabledThumbColor: accent.withValues(alpha: 0.38),
    // 小圆点 + 一圈白边，让拇指在深浅两种底色上都能「浮」起来。
    thumbShape: const RoundSliderThumbShape(
      enabledThumbRadius: 8,
      elevation: 1.5,
      pressedElevation: 3,
    ),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    overlayColor: accent.withValues(alpha: 0.12),
    trackShape: const RoundedRectSliderTrackShape(),
    tickMarkShape: SliderTickMarkShape.noTickMark,
    showValueIndicator: ShowValueIndicator.never,
  );
}

class _SwitchSetting extends StatefulWidget {
  const _SwitchSetting({
    required this.title,
    required this.settingKey,
    this.onChanged,
    this.subtitle,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  });

  final String title;

  final String settingKey;

  final VoidCallback? onChanged;

  final String? subtitle;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  @override
  State<_SwitchSetting> createState() => _SwitchSettingState();
}

class _SwitchSettingState extends State<_SwitchSetting> {
  @override
  Widget build(BuildContext context) {
    // 先取 dynamic 再 `== true` 归一化：老版本 appdata.json 里可能根本没有这个
    // key（新增设置项若漏写进 Settings 的默认值表），直接 `bool v = ...` 会在
    // 运行时抛 `type 'Null' is not a subtype of type 'bool'`，整行渲染成红色报错。
    final dynamic rawValue = _readScopedSetting(
      widget.settingKey,
      comicId: widget.comicId,
      comicSource: widget.comicSource,
      useDeviceSettings: widget.useDeviceSettings,
    );
    final bool value = rawValue == true;

    void toggle(bool v) {
      // 触感只播一次：KcSwitch 内部已经 selectionClick，再放一次会导致「点开关
      // 震两下、点整行震一下」。整行的 onTap 自己补一次（见下面 trailing）。
      setState(() {
        _writeScopedSetting(
          widget.settingKey,
          v,
          comicId: widget.comicId,
          comicSource: widget.comicSource,
          useDeviceSettings: widget.useDeviceSettings,
        );
      });
      // 顺序很重要：`appdata.saveData()` 是**同步**快照（内部立刻 toJson +
      // jsonEncode），所以必须等 onChanged 把「连带设置」写完再落盘。原来的
      // 写法把 onChanged 放在 await 之后，调用方在回调里补写的键永远进不了
      // 这一次写入（例如切到连续模式时顺手把每屏图数改回 1）。
      widget.onChanged?.call();
      () async {
        try {
          await appdata.saveData();
        } catch (e, s) {
          Log.error("Save setting", e, s);
        }
      }();
    }

    return _KcSettingTile(
      title: Text(widget.title),
      subtitle: widget.subtitle,
      trailing: KcSwitch(
        value: value,
        semanticLabel: widget.title,
        onChanged: toggle,
      ),
      onTap: () {
        HapticFeedback.selectionClick();
        toggle(!value);
      },
    );
  }
}

class SelectSetting extends StatefulWidget {
  const SelectSetting({
    super.key,
    required this.title,
    required this.settingKey,
    required this.optionTranslation,
    this.onChanged,
    this.help,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  });

  final String title;

  final String settingKey;

  final Map<String, String> optionTranslation;

  final VoidCallback? onChanged;

  final String? help;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  @override
  State<SelectSetting> createState() => _SelectSettingState();
}

class _SelectSettingState extends State<SelectSetting> {
  dynamic get _value => _readScopedSetting(
    widget.settingKey,
    comicId: widget.comicId,
    comicSource: widget.comicSource,
    useDeviceSettings: widget.useDeviceSettings,
  );

  void _write(dynamic value) {
    setState(() {
      _writeScopedSetting(
        widget.settingKey,
        value,
        comicId: widget.comicId,
        comicSource: widget.comicSource,
        useDeviceSettings: widget.useDeviceSettings,
      );
    });
    // 先让调用方写连带设置，再同步落盘（saveData 是同步快照）。
    widget.onChanged?.call();
    appdata.saveData();
  }

  @override
  Widget build(BuildContext context) {
    final value = _value;
    // 存储值不在选项表里时（旧版本遗留值、选项键改过名），显示原始值而不是
    // 「None」：后者看起来像「没设置」，用户既不知道哪里坏了，也看不出当前
    // 到底存的是什么，只能瞎猜着重新选一次。
    final raw = value?.toString() ?? '';
    final current =
        widget.optionTranslation[value]?.tl ?? (raw.isEmpty ? "None".tl : raw);

    return _KcSettingTile(
      title: Row(
        children: [
          Flexible(child: Text(widget.title, overflow: TextOverflow.ellipsis)),
          if (widget.help != null) ...[
            const SizedBox(width: 4),
            _KcHelpButton(widget.help!),
          ],
        ],
      ),
      value: current,
      trailing: const _KcChevron(down: true),
      onTap: () => _showMenu(context),
    );
  }

  void _showMenu(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox;
    final offset = renderBox.localToGlobal(Offset.zero);
    final rect = offset & renderBox.size;
    final keys = widget.optionTranslation.keys.toList();
    // 选中态用品牌强调色；暗色零彩色，改用中性灰（主题 primary），菜单里不再冒红。
    final accentText = kcBrandAdaptive(context);
    // 锚点必须落在行的右端，否则菜单会从屏幕左边弹出来：
    // showMenu 按「position.left < position.right 就向右展开」定位，
    // 传入整行（左 0 / 右 = 屏宽）时永远得到 left = 0。这里只传行右端
    // 1px 宽的一条，菜单被屏幕右边界挤回来后自然右对齐到值的下方。
    // top 取行的下沿：菜单从这一行「下面」展开，不会盖住当前值。
    final anchor = Rect.fromLTWH(
      rect.right - 1,
      rect.bottom + 6,
      1,
      rect.height,
    );
    showMenu(
      context: context,
      position: RelativeRect.fromRect(
        anchor,
        Offset.zero & MediaQuery.of(context).size,
      ),
      // 下拉宽度统一：太窄时「简体中文」这类值会贴着边，太宽又不像下拉。
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      items: keys.map((key) {
        final selected = key == _value;
        return PopupMenuItem(
          value: key,
          height: App.isMobile ? 44 : 38,
          padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
          child: Row(
            children: [
              // 选中项前放一枚主色对勾：菜单里也能一眼看出当前值。
              SizedBox(
                width: 24,
                child: selected
                    ? KcIcon(Symbols.check_rounded, size: 18, color: accentText)
                    : null,
              ),
              Expanded(
                child: Text(
                  widget.optionTranslation[key]!.tl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: selected
                      ? TextStyle(
                          color: accentText,
                          fontWeight: FontWeight.w600,
                        )
                      : null,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    ).then((value) {
      // showMenu 的 Future 在用户点外部/返回键时也会完成，那时本页可能已经
      // 被关掉（阅读器设置在浮层里，上层弹窗一关就跟着走），_write 里的
      // setState 会直接炸。
      if (!mounted) return;
      if (value != null && value != _value) {
        _write(value);
      }
    });
  }
}

class _SliderSetting extends StatefulWidget {
  const _SliderSetting({
    required this.title,
    required this.settingsIndex,
    required this.interval,
    required this.min,
    required this.max,
    this.onChanged,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
    this.valueSuffix = '',
    this.divisions,
    this.roundToInt = false,
  });

  final String title;

  final String settingsIndex;

  final double interval;

  final double min;

  final double max;

  final VoidCallback? onChanged;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  final String valueSuffix;

  /// When null, the slider is continuous (free drag). Otherwise snaps to
  /// the given number of divisions.
  final int? divisions;

  /// When true, the value is rounded to the nearest integer before storing.
  final bool roundToInt;

  @override
  State<_SliderSetting> createState() => _SliderSettingState();
}

class _SliderSettingState extends State<_SliderSetting> {
  /// 拖动期间只改内存值，停手 350ms 后再落盘并通知父页。
  ///
  /// 原来 onChanged 里直接 `saveData()`：Slider 按指针帧回调，一次拖动就是
  /// 几十次「写 appdata.json + syncdata.json + 触发一次 WebDAV 全量上传」，
  /// 而 saveData 内部还有 `while (_isSavingData) await 20ms` 自旋排队 ——
  /// 越拖越卡，开着同步时上传队列能滚到几十个。onChanged 回调节流到停手后，
  /// 父页（阅读器设置）也不会每帧整页重建。
  Timer? _saveDebounce;

  @override
  void dispose() {
    // 定时器还活着 = 有一次拖动写在内存里但还没落盘。只 cancel 不补存的话，
    // 拖完 350ms 内点返回/关浮层，值就只活在内存里，重启即丢。
    if (_saveDebounce?.isActive ?? false) {
      _saveDebounce!.cancel();
      appdata.saveData();
    }
    super.dispose();
  }

  dynamic get _rawValue => _readScopedSetting(
    widget.settingsIndex,
    comicId: widget.comicId,
    comicSource: widget.comicSource,
    useDeviceSettings: widget.useDeviceSettings,
  );

  void _write(dynamic v) {
    _writeScopedSetting(
      widget.settingsIndex,
      v,
      comicId: widget.comicId,
      comicSource: widget.comicSource,
      useDeviceSettings: widget.useDeviceSettings,
    );
  }

  void _commit() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), () {
      appdata.saveData();
      if (!mounted) return;
      widget.onChanged?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 兼容 null / 字符串（手工改过的 json、第三方备份导入、新增项漏写默认值）：
    // 直接 `.toDouble()` 会抛 NoSuchMethodError，整行渲染成红色报错块。开关行
    // 早就做了同样的归一化，滑块此前漏了。
    final raw = _rawValue;
    final value = raw is num
        ? raw.toDouble()
        : (raw == null ? widget.min : double.tryParse(raw.toString()) ?? widget.min);

    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceXs, kcSpaceLg, kcSpaceXs),
      child: _SettingHighlightBox(
        matchText: widget.title,
        borderRadius: kcRadius16,
        child: Material(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceMd, kcSpaceLg, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: kcBody,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _KcValuePill('${_formatValue(value)}${widget.valueSuffix}'),
                  ],
                ),
              ),
              Padding(
                // 轨道两端与标题文字对齐并留出卡内缩进，避免滑块圆点贴边被裁切。
                padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                child: SliderTheme(
                  data: _kcSliderThemeData(context),
                  child: Slider(
                    value: value.clamp(widget.min, widget.max),
                    padding: EdgeInsets.zero,
                    onChanged: (value) {
                      final v = widget.roundToInt
                          ? value.round()
                          : (value.toInt() == value ? value.toInt() : value);
                      setState(() {
                        _write(v);
                      });
                      _commit();
                    },
                    divisions:
                        widget.divisions ??
                        ((widget.max - widget.min) / widget.interval).toInt(),
                    min: widget.min,
                    max: widget.max,
                  ),
                ),
              ),
              const SizedBox(height: kcSpaceSm),
            ],
          ),
        ),
      ),
    );
  }

  /// 值显示：整数不带小数点；带小数的（如缩略图缩放 1.05）保留到两位并去掉
  /// 无意义的尾零。旧实现一律 `toInt()`，1.05 会显示成「1」，与实际缩放不符。
  String _formatValue(double value) {
    if ((value - value.round()).abs() < 0.001) {
      return '${value.round()}';
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }
}

class _PopupWindowSetting extends StatelessWidget {
  const _PopupWindowSetting({required this.title, required this.builder});

  final Widget Function() builder;

  final String title;

  @override
  Widget build(BuildContext context) {
    return _KcSettingTile(
      title: Text(title),
      trailing: const _KcChevron(),
      onTap: () {
        showPopUpWidget(App.rootContext, builder());
      },
    );
  }
}

class _MultiPagesFilter extends StatefulWidget {
  const _MultiPagesFilter({
    required this.title,
    required this.settingsIndex,
    required this.pages,
  });

  final String title;

  final String settingsIndex;

  // key - name
  final Map<String, String> pages;

  @override
  State<_MultiPagesFilter> createState() => _MultiPagesFilterState();
}

class _MultiPagesFilterState extends State<_MultiPagesFilter> {
  late List<String> keys;

  @override
  void initState() {
    // settings 里的值可能被旧版本 / 导入的备份写成 null 或非 List（`searchSources`
    // 的默认值就是 null，只靠一次迁移才变成 List）。直接 List.from 会在打开这一行
    // 时抛 NoSuchMethodError，整页红屏且没有恢复入口。
    final raw = appdata.settings[widget.settingsIndex];
    keys = raw is List ? raw.map((e) => '$e').toList() : <String>[];
    keys.remove("");
    super.initState();
  }

  @override
  void dispose() {
    // 延后到本帧的 dispose 完成后再写回：updateSetting() 会 saveData() →
    // notifyListeners，在 dispose 期间同步触发会让其他监听者在这棵子树已失效时
    // setState。
    Future.microtask(updateSetting);
    // 外部创建的 ScrollController 不会被 ScrollView 自动释放，必须自己关。
    scrollController.dispose();
    super.dispose();
  }

  var reorderWidgetKey = UniqueKey();
  var scrollController = ScrollController();
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    var tiles = keys.map((e) => buildItem(e)).toList();

    var view = ReorderableBuilder<String>(
      key: reorderWidgetKey,
      scrollController: scrollController,
      longPressDelay: App.isDesktop
          ? const Duration(milliseconds: 100)
          : const Duration(milliseconds: 500),
      dragChildBoxDecoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 5,
            offset: Offset(0, 2),
            spreadRadius: 2,
          ),
        ],
      ),
      onReorder: (reorderFunc) {
        setState(() {
          keys = List.from(reorderFunc(keys));
        });
      },
      children: tiles,
      builder: (children) {
        return GridView(
          key: _key,
          controller: scrollController,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 1,
            mainAxisExtent: 52,
          ),
          children: children,
        );
      },
    );

    return PopUpWidgetScaffold(
      title: widget.title,
      tailing: [
        if (keys.length < widget.pages.length)
          Button.text(
            onPressed: showAddDialog,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KcIcon(Symbols.add_circle_rounded, size: 18),
                const SizedBox(width: 6),
                Text("Add".tl),
              ],
            ),
          ),
      ],
      body: view,
    );
  }

  Widget buildItem(String key) {
    final cs = Theme.of(context).colorScheme;
    Widget removeButton = SizedBox(
      width: 40,
      height: 40,
      child: IconButton(
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        tooltip: "Delete".tl,
        onPressed: () {
          setState(() {
            keys.remove(key);
          });
        },
        icon: KcIcon(Symbols.delete_rounded, size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.55)),
      ),
    );

    return _KcSettingTile(
      key: Key(key),
      title: Text(widget.pages[key] ?? "(Invalid) $key"),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          removeButton,
          const SizedBox(width: 4),
          KcIcon(Symbols.menu_rounded, size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.42)),
        ],
      ),
      compact: true,
      showDivider: false,
    );
  }

  void showAddDialog() {
    var canAdd = <String, String>{};
    widget.pages.forEach((key, value) {
      if (!keys.contains(key)) {
        canAdd[key] = value;
      }
    });
    var selected = <String>[];
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Add".tl,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: canAdd.entries
                    .map(
                      (e) => CheckboxListTile(
                        value: selected.contains(e.key),
                        title: Text(e.value),
                        key: Key(e.key),
                        onChanged: (value) {
                          setState(() {
                            if (value!) {
                              selected.add(e.key);
                            } else {
                              selected.remove(e.key);
                            }
                          });
                        },
                      ),
                    )
                    .toList(),
              ),
              actions: [
                if (selected.length < canAdd.length)
                  Button.text(
                    child: Text("Select All".tl),
                    onPressed: () {
                      setState(() {
                        selected = canAdd.keys.toList();
                      });
                    },
                  )
                else
                  Button.text(
                    child: Text("Deselect All".tl),
                    onPressed: () {
                      setState(() {
                        selected.clear();
                      });
                    },
                  ),
                const SizedBox(width: 8),
                Button.filled(
                  color: selected.isEmpty
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : null,
                  onPressed: () {
                    if (selected.isEmpty) return;
                    this.setState(() {
                      keys.addAll(selected);
                    });
                    Navigator.pop(context);
                  },
                  child: Text("Add".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void updateSetting() {
    appdata.settings[widget.settingsIndex] = keys;
    appdata.saveData();
  }
}

/// 破坏性操作的胶囊按钮。
///
/// 删除类操作不该和「测试下载源」这种普通动作用同一颗中性灰按钮：
/// 淡红底 + 红字既点明后果，又比整块高饱和红克制，不会在设置页里抢焦点。
class _KcDangerButton extends StatelessWidget {
  const _KcDangerButton({required this.label, required this.onPressed});

  final String label;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 破坏性操作保留语义红：即便深色零彩色，删除类动作也不能退化成中性灰，
    // 否则用户难以第一时间识别「这是危险操作」。
    final accent = kcBrandColor;
    final fg = isDark ? kcBrandColorOnDark : kcBrandColor;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(kcPillRadius),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
            borderRadius: BorderRadius.circular(kcPillRadius),
            border: Border.all(
              color: accent.withValues(alpha: isDark ? 0.20 : 0.14),
              // 与全站发丝线同粗（旧值 0.6 在 3x 屏上比相邻元素细一档）。
              width: kcHairline,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                // 固定尺寸的色点标签属于 kcFont13 的「等宽容器」例外，
                // 用阶梯常量而不是算式，避免再造一个非阶梯字号。
                fontSize: kcFont13,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallbackSetting extends StatelessWidget {
  const _CallbackSetting({
    required this.title,
    required this.callback,
    required this.actionTitle,
    this.subtitle,
    this.destructive = false,
  });

  final String title;

  final String? subtitle;

  final VoidCallback callback;

  final String actionTitle;

  /// 删除 / 清空这类不可逆操作传 true，按钮转成淡红底红字。
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return _KcSettingTile(
      title: Text(title),
      subtitle: subtitle,
      trailing: destructive
          ? _KcDangerButton(label: actionTitle, onPressed: callback)
          : Button.normal(
              onPressed: callback,
              child: Text(actionTitle),
            ).fixHeight(28),
      onTap: callback,
    );
  }
}

class _SettingPartTitle extends StatelessWidget {
  const _SettingPartTitle({required this.title, required this.icon});

  final String title;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    // 分区标题全库唯一实现：字号 / 字重 / 字距 / 颜色 / 内缩都由
    // KcSectionHeader 决定，这里只保留「包成 sliver」这一层差异。
    return SliverToBoxAdapter(
      child: KcSectionHeader(title: title, icon: icon),
    );
  }
}
