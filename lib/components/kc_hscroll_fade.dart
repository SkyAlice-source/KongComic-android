import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/design_tokens.dart';

/// 横向滚动行的两端渐隐遮罩。
///
/// 溢出侧显示一条「页面底色 → 透明」的遮罩，滚到尽头一侧自动收起，把
/// 「这边还能滑」变成可扫视的提示，避免 chip / 标签被容器边缘硬切半截。
/// 视觉口径与 AppTabBar 的 tab 渐隐一致（宽度 kcSpaceLg + kcSpaceMd），
/// 区别只在这里封装成可复用组件：[builder] 拿到内部自建的
/// [ScrollController]，必须挂到唯一的横向可滚动子节点上。
class KcHScrollFade extends StatefulWidget {
  const KcHScrollFade({
    super.key,
    required this.builder,
    this.background,
  });

  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  /// 渐隐的起始色，默认取当前页面的 scaffold 底色。
  final Color? background;

  @override
  State<KcHScrollFade> createState() => _KcHScrollFadeState();
}

class _KcHScrollFadeState extends State<KcHScrollFade> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.builder(context, _controller),
        // IgnorePointer：遮罩只是视觉提示，不能拦下边缘 chip 的点击。
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                if (!_controller.hasClients) return const SizedBox.shrink();
                final position = _controller.position;
                final canLeft = position.pixels > 1;
                // 首帧 viewport 未布局时 maxScrollExtent 内部为空，必须由
                // hasContentDimensions 守卫；false 时先收起右侧，布局完成后
                // 随通知重建。
                final canRight = position.hasContentDimensions &&
                    position.pixels < position.maxScrollExtent - 1;
                if (!canLeft && !canRight) return const SizedBox.shrink();
                final bg = widget.background ??
                    Theme.of(context).scaffoldBackgroundColor;
                return Row(
                  children: [
                    if (canLeft) _KcEdgeFade(bg: bg, left: true),
                    const Spacer(),
                    if (canRight) _KcEdgeFade(bg: bg, left: false),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _KcEdgeFade extends StatelessWidget {
  const _KcEdgeFade({required this.bg, required this.left});

  final Color bg;
  final bool left;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: kcSpaceLg + kcSpaceMd,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: left ? Alignment.centerLeft : Alignment.centerRight,
          end: left ? Alignment.centerRight : Alignment.centerLeft,
          colors: [bg, bg.withValues(alpha: 0)],
        ),
      ),
    );
  }
}
