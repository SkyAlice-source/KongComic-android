import 'package:material_ui/material_ui.dart';
import 'kc_icon.dart';
import 'kc_motion.dart';

import 'package:kong_comic/design_tokens.dart';

/// 通用「选中态胶囊」：选中 = 墨黑实心（`cs.onSurface` 底 + `cs.surface` 反色字，
/// 深色 / AMOLED 自动反白）；未选中支持透明发丝描边（默认）或纯白卡片底 + 轻描边
/// （`surface: true`，用于冷净灰画布上的筛选行）。
///
/// 取代散落各页的手写选中胶囊，保证全站筛选胶囊形状、按压缩放、48dp 命中区与
/// 明暗配色完全一致。行式胶囊（侧栏文件夹行，带计数徽标 / trailing）结构不同，
/// 勿强行套用。
class KcPillChip extends StatelessWidget {
  const KcPillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.height = 32,
    this.horizontalPadding = 14,
    this.count,
    this.showArrow = false,
    this.soft = false,
    this.surface = false,
  });

  final String label;

  final bool selected;

  final VoidCallback onTap;

  /// HugeIcons 路径数据（`IconData`，不是 IconData），可选。
  final IconData? icon;

  final double height;

  final double horizontalPadding;

  /// B · 计数徽标：书库筛选行里直接把「这个条件命中几本」写在 chip 上，
  /// 不必再打开面板才知道结果数。
  final int? count;

  /// 排序 chip 的「可展开」提示；排序与筛选同处一行但语义独立。
  final bool showArrow;

  /// 分类页同款柔光样式（方案 B）：未选 = 中性灰底（无描边），
  /// 选中 = 柔光红底（[kcAccentSurface]）+ 品牌色粗体字（[kcBrandAdaptive]）。
  final bool soft;

  /// 实底胶囊模式：未选 = `surfaceContainerLow` 纯白/抬升底 + `kcTonalBorder` 轻描边 +
  /// `onSurface` 深色字，适配冷净灰画布上的主筛选行（分类 / 漫画源 / 源仓库）。
  final bool surface;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bgColor = soft
        ? (selected
              ? kcAccentSurface(context, alpha: 0.14)
              : cs.surfaceContainerHigh)
        : (selected
              ? cs.onSurface
              : (surface ? cs.surfaceContainerLow : Colors.transparent));
    final fgColor = soft
        ? (selected ? kcBrandAdaptive(context) : cs.onSurfaceVariant)
        : (selected
              ? cs.surface
              : (surface ? cs.onSurface : cs.onSurfaceVariant));
    final borderColor = surface ? kcTonalBorder(context) : kcHairlineColor(context);
    // 视觉仍是 30/32dp 的窄胶囊，但外层 48dp 命中区补齐触控下限：过去
    // InkWell 只有 32dp 高，相邻胶囊靠得很近时极易点空。改用 minHeight
    // 约束后，大字号（1.5x–2.0x）下纵向自动撑开，不再截字或溢出。
    return Semantics(
      button: true,
      selected: selected,
      child: KcPressScale(
        pressedScale: 0.96,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kcMinTapTarget),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(kcPillRadius),
              child: Center(
                child: AnimatedContainer(
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  constraints: BoxConstraints(minHeight: height),
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: kcSpaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(kcPillRadius),
                    border: soft
                        ? null
                        : Border.all(
                            color: selected
                                ? Colors.transparent
                                : borderColor,
                            width: kcHairline,
                          ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        KcIcon(icon!, size: 15, color: fgColor),
                        const SizedBox(width: kcSpaceXs),
                      ],
                      // 长源名 / 长译文不能把胶囊撑到压住相邻控件：给一个
                      // 明确上限并省略，比 Flexible 依赖父级约束更稳。
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: soft ? kcCaption : kcBody,
                            height: 1.2,
                            fontWeight: selected
                                ? (soft ? FontWeight.w700 : FontWeight.w600)
                                : FontWeight.w500,
                            color: fgColor,
                          ),
                        ),
                      ),
                      if (count != null) ...[
                        const SizedBox(width: kcSpaceXs),
                        Text(
                          '$count',
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w600,
                            color: fgColor,
                          ),
                        ),
                      ],
                      if (showArrow) ...[
                        const SizedBox(width: kcSpaceXs),
                        KcIcon(
                          Symbols.keyboard_arrow_down_rounded,
                          size: 13,
                          color: fgColor,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
