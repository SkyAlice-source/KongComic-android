import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/design_tokens.dart';

import 'kc_icon.dart';
import 'kc_motion.dart';

/// 全站主 CTA 胶囊（继续阅读 / 开始阅读 / Read）的唯一实现。
///
/// 收敛前同一颗按钮有四套写法：首页 Bento 英雄区（onSurface 黑底 + 红箭头、
/// 高 36）、首页经典英雄区（品牌红底、高 48）、历史页续读卡（品牌红底、视觉
/// 高约 28）、详情页主胶囊（onSurface 黑底 + 红箭头、高 48）。同一个动作在
/// 不同页面颜色和高度都不一样，用户没法形成「主操作长什么样」的条件反射。
///
/// 统一后的规则：
/// - 浅色 / 深色：品牌红 [kcAccentColor] 底 + 白字 [kcOnAccent]；
/// - AMOLED：中性深灰 [ColorScheme.surfaceContainerHighest] 底 + 白字（零彩色）；
/// - 高度默认 [kcMinTapTarget]，触控区与视觉一致，不再随页面缩水。
///   例外：首页英雄区两颗胶囊并排、都在首屏里抢空间，允许传 [height]
///   收一档（40dp 仍是舒适触控高度）；图标与水平留白随之缩小。
class KcPrimaryCta extends StatelessWidget {
  const KcPrimaryCta({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Symbols.play_arrow_rounded,
    this.trailing,
    this.expand = false,
    this.height = kcMinTapTarget,
  });

  final String label;

  final VoidCallback onTap;

  final IconData icon;

  /// 胶囊右侧的附注（详情页的「卷01 · P44/198」「215 章节」）。传入后胶囊自动
  /// 铺满可用宽度、附注贴右；不传则按内容宽度居中/紧凑。
  final Widget? trailing;

  /// 是否铺满父级宽度。附注存在时自动铺满，无需重复传。
  final bool expand;

  /// 胶囊高度。默认全站标准 [kcMinTapTarget]；并排双钮场景可收至 40dp。
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = kcIsAmoled() ? cs.surfaceContainerHighest : kcAccentColor(context);
    final spread = expand || trailing != null;
    final compact = height < kcMinTapTarget;
    return KcPressScale(
      pressedScale: 0.98,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: spread ? double.infinity : null,
            height: height,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? kcSpaceMd : kcSpace18,
              ),
              child: Row(
                mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  KcIcon(
                    icon,
                    size: compact ? 18 : 20,
                    filled: true,
                    color: kcOnAccent(context),
                  ),
                  const SizedBox(width: kcSpaceSm),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: kcBody,
                      fontWeight: FontWeight.w600,
                      color: kcOnAccent(context),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: kcSpaceMd),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: trailing!,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
