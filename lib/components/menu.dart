part of "components.dart";

void showMenuX(
  BuildContext context,
  Offset location,
  List<MenuEntry> entries, {
  Size? anchorSize,
  String? title,
  bool darkFrosted = false,
}) {
  if (App.isMobile) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => _KcMenuBottomSheet(
        entries: entries,
        title: title,
        darkFrosted: darkFrosted,
      ),
    );
    return;
  }
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(_MenuRoute(entries, location, anchorSize));
}

class _KcMenuBottomSheet extends StatelessWidget {
  const _KcMenuBottomSheet({
    required this.entries,
    this.title,
    required this.darkFrosted,
  });

  final List<MenuEntry> entries;
  final String? title;
  final bool darkFrosted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = darkFrosted || cs.brightness == Brightness.dark;
    final sheetBg = darkFrosted
        ? kcReaderHudBg.withValues(alpha: 0.94)
        : (isDark ? cs.surfaceContainerHigh : cs.surface);
    final cardBg = darkFrosted
        ? Colors.white.withValues(alpha: 0.08)
        : cs.surfaceContainerLow;
    final fg = darkFrosted ? Colors.white : cs.onSurface;
    final subFg = darkFrosted
        ? Colors.white.withValues(alpha: 0.65)
        : cs.onSurfaceVariant;
    final dividerColor = darkFrosted
        ? Colors.white.withValues(alpha: 0.10)
        : kcTonalBorder(context);

    // 按 MenuEntry.divider() 拆成多个 22dp 分组卡片，破坏性或独立操作自然分组。
    final groups = <List<MenuEntry>>[];
    var current = <MenuEntry>[];
    for (final e in entries) {
      if (e.isDivider) {
        if (current.isNotEmpty) {
          groups.add(current);
          current = <MenuEntry>[];
        }
      } else {
        current.add(e);
      }
    }
    if (current.isNotEmpty) groups.add(current);

    Widget buildRow(MenuEntry entry) {
      if (entry.child != null) {
        return InkWell(
          onTap: () {
            Navigator.of(context).pop();
            entry.onCustomTap?.call();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kcSpaceMd,
              vertical: kcSpaceSm,
            ),
            child: entry.child,
          ),
        );
      }
      final rowColor = entry.color ?? fg;
      return InkWell(
        onTap: () {
          Navigator.of(context).pop();
          entry.onClick();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kcMinTapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kcSpaceLg,
              vertical: kcSpaceMd,
            ),
            child: Row(
              children: [
                if (entry.icon != null) ...[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: darkFrosted
                          ? Colors.white.withValues(alpha: 0.10)
                          : kcTonalChip(context),
                      borderRadius: BorderRadius.circular(kcRadius10),
                    ),
                    alignment: Alignment.center,
                    child: IconTheme.merge(
                      data: IconThemeData(color: rowColor, size: 18),
                      child: entry.icon!,
                    ),
                  ),
                  const SizedBox(width: kcSpaceMd),
                ],
                Expanded(
                  child: Text(
                    entry.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w500,
                      color: rowColor,
                    ),
                  ),
                ),
                KcIcon(
                  Symbols.chevron_right_rounded,
                  size: 18,
                  color: subFg.withValues(alpha: 0.55),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget content = Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
        border: Border(
          top: BorderSide(color: dividerColor, width: kcHairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: kcSpaceSm,
                    bottom: kcSpaceXs,
                  ),
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: subFg.withValues(alpha: 0.30),
                      borderRadius: BorderRadius.circular(kcPillRadius),
                    ),
                  ),
                ),
              ),
              if (title != null && title!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    kcSpaceLg,
                    kcSpaceXs,
                    kcSpaceLg,
                    kcSpaceSm,
                  ),
                  child: Text(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcSectionTitle,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    kcSpaceLg,
                    kcSpaceXs,
                    kcSpaceLg,
                    kcSpaceLg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var g = 0; g < groups.length; g++) ...[
                        if (g > 0) const SizedBox(height: kcSpaceMd),
                        Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(kcRadius22),
                            border: Border.all(
                              color: dividerColor,
                              width: kcHairline,
                            ),
                            boxShadow: darkFrosted
                                ? null
                                : kcClashCardShadow(context),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Material(
                            color: Colors.transparent,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < groups[g].length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      thickness: kcHairline,
                                      indent: kcSpaceLg,
                                      endIndent: kcSpaceLg,
                                      color: dividerColor,
                                    ),
                                  buildRow(groups[g][i]),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (darkFrosted) {
      content = ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
        child: BlurEffect(blurSigma: 18, child: content),
      );
    }
    return content;
  }
}

class _MenuRoute<T> extends PopupRoute<T> {
  final List<MenuEntry> entries;

  final Offset location;

  /// 触发按钮的尺寸。传了才按「贴按钮下方、右边缘对齐」弹出；
  /// 不传（长按 / 右键这类以触点为锚的场景）保持左上角对齐的原行为。
  final Size? anchorSize;

  _MenuRoute(this.entries, this.location, this.anchorSize);

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "menu";

  double get entryHeight => App.isMobile ? 42 : 36;

  /// 每项高度：分隔线更矮、自定义行（如排序分段控件）按内容估高，
  /// 用于弹层定位时预估总高。
  double _entryHeight(MenuEntry e) {
    if (e.isDivider) return 9;
    if (e.child != null) return 40;
    return entryHeight;
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    // 宽度按内容定：有自定义行（分段控件）最宽；有图标行次之；纯文字最窄。
    // 240 保证日语排序标签（如「最近の追加」5 字）在三等分分段里不省略。
    final size = MediaQuery.of(context).size;
    const margin = 10.0;
    // 动作项从底部面板搬进 ⋮ 之后，大字号下固定 180dp 会把「进入多选模式」
    // 压成「进入多选…」（font 1.3 实拍）。菜单宽度随系统字号同步放大，
    // 再夹回屏宽内；图标与文字的间距保持不变。
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    var width =
        (entries.any((e) => e.child != null)
            ? 240.0
            : entries.any((e) => e.icon != null)
            ? 180.0
            : 160.0) *
        textScale;
    width = math.min(width, size.width - margin * 2);
    const gap = 6.0;
    // 总高只用于定位估算；真正渲染时由 ConstrainedBox + 滚动兜底，
    // 大字号/长菜单在矮屏上不会再溢出到屏幕外。
    final estimated =
        16 + entries.fold<double>(0, (sum, e) => sum + _entryHeight(e));
    final maxHeight = math.max(120.0, size.height - margin * 2);
    final height = math.min(estimated, maxHeight);

    var left = anchorSize == null
        ? location.dx
        // 右边缘与按钮右边缘对齐：菜单展开后不盖住触发按钮本身。
        : location.dx + anchorSize!.width - width;
    if (left + width > size.width - margin) {
      left = size.width - width - margin;
    }
    if (left < margin) left = margin;

    var top = anchorSize == null
        ? location.dy
        : location.dy + anchorSize!.height + gap;
    if (top + height > size.height - margin) {
      // 下方放不下：翻到按钮上方；上方也放不下就贴底并交给滚动。
      final above = location.dy - height - gap;
      top = above >= margin
          ? above
          : math.max(margin, size.height - height - margin);
    }
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kcRadius20),
              border: context.brightness == Brightness.dark
                  ? Border.all(color: context.colorScheme.outlineVariant)
                  : null,
              boxShadow: [
                BoxShadow(
                  color: context.colorScheme.shadow.withValues(alpha: 0.2),
                  blurRadius: 8,
                  blurStyle: BlurStyle.outer,
                ),
              ],
            ),
            child: BlurEffect(
              borderRadius: BorderRadius.circular(kcRadius20),
              child: Material(
                color: context.colorScheme.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(kcRadius20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: width,
                    maxHeight: maxHeight,
                  ),
                  child: Container(
                    width: width,
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 6,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: entries
                            .map((e) => buildEntry(e, context))
                            .toList(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget buildEntry(MenuEntry entry, BuildContext context) {
    // 分组分隔线：不响应点击，只画一条发丝线把不同性质的操作隔开。
    if (entry.isDivider) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm, vertical: 3),
        child: Divider(
          height: 1,
          thickness: 0.6,
          color: context.colorScheme.outlineVariant,
        ),
      );
    }
    // 自定义整行（如菜单顶部的排序分段控件）：内容由调用方提供，
    // 行内子控件自己处理手势；包裹层负责点击后关闭菜单并触发回调。
    if (entry.child != null) {
      return InkWell(
        borderRadius: BorderRadius.circular(kcRadius20),
        onTap: () {
          Navigator.of(context).pop();
          entry.onCustomTap?.call();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kcSpaceSm, 2, kcSpaceSm, kcSpaceSm),
          child: entry.child,
        ),
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(kcRadius20),
      onTap: () {
        Navigator.of(context).pop();
        entry.onClick();
      },
      child: SizedBox(
        height: entryHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
          child: Row(
            children: [
              if (entry.icon != null) entry.icon!,
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  entry.text,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: entry.color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Duration get transitionDuration =>
      AppAnimations.duration(const Duration(milliseconds: 200));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: animation.drive(
        Tween<double>(begin: 0, end: 1).chain(CurveTween(curve: Curves.ease)),
      ),
      child: child,
    );
  }
}

class MenuEntry {
  final String text;
  final Widget? icon;
  final Color? color;
  final void Function() onClick;

  /// 分组分隔线：只画线，不渲染文字。
  final bool isDivider;

  /// 自定义整行内容（如排序分段控件），点击后关闭菜单并触发 [onCustomTap]。
  final Widget? child;
  final void Function()? onCustomTap;

  /// 分隔线 / 自定义行没有菜单动作。用静态方法引用代替内联 `() {}`：
  /// 初始化列表里的空函数体 `{}` 会被解析器误认为构造函数体。
  static void _noOp() {}

  MenuEntry({required this.text, this.icon, this.color, required this.onClick})
    : isDivider = false,
      child = null,
      onCustomTap = null;

  /// 菜单内的分组分隔线。
  MenuEntry.divider()
    : text = "",
      icon = null,
      color = null,
      onClick = _noOp,
      isDivider = true,
      child = null,
      onCustomTap = null;

  /// 自定义整行（分段控件、预览块等）。
  MenuEntry.custom(Widget rowChild, {void Function()? rowAction})
    : text = "",
      icon = null,
      color = null,
      onClick = _noOp,
      isDivider = false,
      child = rowChild,
      onCustomTap = rowAction;
}
