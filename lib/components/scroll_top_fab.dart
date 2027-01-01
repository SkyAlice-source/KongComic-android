import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/components/components.dart';

/// 回顶按钮显隐用的「自动淡出」布尔通知器。
///
/// 常驻右下角的 56dp FAB 会长期压住列表项的三点菜单 / 时间 / 标签
/// （v1.6.6 真机验收 P0：历史页、收藏页、发现页均复现）。各页面沿用原有的
/// 滚动方向判断（上滑显示、下滑隐藏），这里只加一层保证：每次置为 true 后
/// 静止 [idle] 即自动归 false，按钮不会一直挂在内容上遮挡操作列。
class AutoHideValueNotifier extends ValueNotifier<bool> {
  AutoHideValueNotifier(super.value, {
    this.idle = const Duration(milliseconds: 2200),
  });

  final Duration idle;

  Timer? _timer;

  @override
  set value(bool next) {
    super.value = next;
    _timer?.cancel();
    if (next) {
      _timer = Timer(idle, () => super.value = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// 回顶悬浮按钮的统一样式。
///
/// 配色与翻页胶囊共用 [kcFloatingGlassColors]：两个控件经常同屏（发现页分页
/// 模式底部并排），一处改两处一起变，不会出现「一个半透明、一个实心」。
({Color background, Color foreground, BorderSide? side}) scrollTopFabColors(
  BuildContext context,
) => kcFloatingGlassColors(context);

/// 统一的「回到顶部」悬浮按钮。
///
/// 三个页面（发现页 / 历史页 / 漫画详情页）共用此组件，确保图标、尺寸、
/// 圆角、明暗样式完全一致。[avoidNavBar] 为 true 时（带底部导航栏的页面）
/// 自动抬升到 [NaviPane] 之上，避免被导航栏遮挡，同时也与无导航栏的详情页
/// 形成一致的视觉基线。
class ScrollTopFab extends StatelessWidget {
  final VoidCallback onPressed;
  final bool avoidNavBar;
  final String? heroTag;

  const ScrollTopFab({
    super.key,
    required this.onPressed,
    this.avoidNavBar = false,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final colors = scrollTopFabColors(context);
    final fab = FloatingActionButton(
      heroTag: heroTag,
      // Material 3 Expressive：标准尺寸（56dp）实心 FAB，比 mini 更具存在感。
      mini: false,
      onPressed: onPressed,
      shape: CircleBorder(side: colors.side ?? BorderSide.none),
      backgroundColor: colors.background,
      foregroundColor: colors.foreground,
      elevation: 0,
      highlightElevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      disabledElevation: 0,
      child: KcIcon(Symbols.keyboard_arrow_up_rounded, size: 22),
    );
    if (avoidNavBar) {
      return Padding(
        padding: EdgeInsets.only(bottom: NaviPane.of(context).bottomBarHeight),
        child: fab,
      );
    }
    return fab;
  }
}
