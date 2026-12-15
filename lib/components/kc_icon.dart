import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/design_tokens.dart';
export 'package:material_symbols_icons/symbols.dart';

/// 全站统一图标组件（Material Symbols Rounded）。
///
/// 规范：
/// - 默认线性态：`fill: 0, weight: 400, opticalSize: 24`；
/// - 选中态 / 主 CTA：传 `filled: true`，自动切为 `fill: 1, weight: 500`。
/// - 当 [animateFill] 为 true（如底栏 Tab），`fill` 与 `weight` 会在 180ms 内平滑插值。
class KcIcon extends StatelessWidget {
  const KcIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.filled = false,
    this.animateFill = false,
    this.weight,
    this.opticalSize = 24,
    this.semanticLabel,
  });

  final IconData icon;
  final double? size;
  final Color? color;
  final bool filled;
  final bool animateFill;
  final double? weight;
  final double opticalSize;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (animateFill && !kcReduceMotion(context)) {
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(end: filled ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => Icon(
          icon,
          size: size,
          color: color,
          fill: t,
          weight: weight ?? (400.0 + 100.0 * t),
          opticalSize: opticalSize,
          semanticLabel: semanticLabel,
        ),
      );
    }
    return Icon(
      icon,
      size: size,
      color: color,
      fill: filled ? 1.0 : 0.0,
      weight: weight ?? (filled ? 500.0 : 400.0),
      opticalSize: opticalSize,
      semanticLabel: semanticLabel,
    );
  }
}
