import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kong_comic/design_tokens.dart';

/// 卡片 / 胶囊轻按微缩回弹（Clash 手感核心）：
/// 按下 90ms 轻缩至 [pressedScale]（默认 0.97），松手 160ms 弹性回弹至 1.0。
/// 系统开启「减弱动效」时自动退化为无缩放直通。
class KcPressScale extends StatefulWidget {
  const KcPressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
    this.enabled = true,
    this.haptic = false,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;
  final bool haptic;

  @override
  State<KcPressScale> createState() => _KcPressScaleState();
}

class _KcPressScaleState extends State<KcPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    if (value && widget.haptic) {
      HapticFeedback.selectionClick();
    }
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || kcReduceMotion(context)) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: Duration(milliseconds: _pressed ? 90 : 160),
        curve: _pressed ? Curves.easeOutCubic : kcSpring,
        child: widget.child,
      ),
    );
  }
}

/// 收藏红心弹性跳动：当 [active] 由 false 变为 true 时触发 1.0 → 1.24 → 1.0 轻弹与轻震动。
class KcHeartBounce extends StatefulWidget {
  const KcHeartBounce({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<KcHeartBounce> createState() => _KcHeartBounceState();
}

class _KcHeartBounceState extends State<KcHeartBounce>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.24)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.24, end: 1.0)
            .chain(CurveTween(curve: kcSpring)),
        weight: 55,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant KcHeartBounce oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      HapticFeedback.lightImpact();
      if (!kcReduceMotion(context)) {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(scale: _scale, child: widget.child);
  }
}

/// 仪表盘数字轻滚（150ms 轻微上下滑入 + 淡入淡出）。
class KcRollingMetric extends StatelessWidget {
  const KcRollingMetric({
    super.key,
    required this.value,
    required this.style,
  });

  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final reduce = kcReduceMotion(context);
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 150),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        if (reduce) return child;
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.28),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: Text(
        value,
        key: ValueKey(value),
        style: style,
      ),
    );
  }
}

/// 持续旋转包装器（追更检查 / 源测速等进行态反馈）。
class KcSpinningIcon extends StatefulWidget {
  const KcSpinningIcon({
    super.key,
    required this.spinning,
    required this.child,
  });

  final bool spinning;
  final Widget child;

  @override
  State<KcSpinningIcon> createState() => _KcSpinningIconState();
}

class _KcSpinningIconState extends State<KcSpinningIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.spinning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant KcSpinningIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.spinning && _controller.isAnimating) {
      _controller.stop();
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.spinning || kcReduceMotion(context)) {
      return widget.child;
    }
    return RotationTransition(turns: _controller, child: widget.child);
  }
}
