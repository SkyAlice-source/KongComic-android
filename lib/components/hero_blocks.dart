import 'package:material_ui/material_ui.dart';

// MenuEntry / showMenuX 经 components.dart 的 part（menu.dart）导出；
// HugeIcons、design tokens 也全部由 components.dart 转出；
// colorScheme 扩展在 foundation/context.dart；tl / tlParams 在 translations。
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/context.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/utils/translations.dart';

/// 方案 A（收藏/历史页配合主页风格）的公共部件集。
///
/// 全部只使用主页既有设计词汇：品牌红唯一强调色、胶囊 999、卡片圆角
/// 12/20、正文 kcBody / 辅助 kcCaption、hairline 描边。唯一新增图形元素
/// 是 3px 品牌红「页内进度条」——把"读到哪里"从文字升级为可扫视的图形。

/// 历史 / 收藏行封面。
///
/// 必须走项目统一的 [comicCoverImageProvider]（历史走 [HistoryImageProvider]），
/// 而不是裸 `CachedNetworkImage`：后者只发**裸请求**，不带源的 Referer / Cookie /
/// User-Agent，防盗链的源（哔哩漫画、百合会）在历史页、收藏页一律 403，用户看到
/// 的就是一整列灰色占位图标。统一入口还顺带拿到了本地封面兜底和 `cover.` 占位
/// 地址的二次解析。
Widget kcHistoryCoverImage(History history, {BoxFit fit = BoxFit.cover}) {
  final provider = comicCoverImageProvider(history);
  if (provider == null) return const _CoverPlaceholder();
  return Image(
    image: provider,
    fit: fit,
    filterQuality: FilterQuality.high,
    errorBuilder: (_, __, ___) => const _CoverPlaceholder(),
  );
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: KcIcon(Symbols.image_rounded, size: 28, color: context.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
    );
  }
}

/// 3px 页内进度条：方案 A 的统一进度语言。maxPage 未知（null/0）时不渲染。
class KcPageProgressBar extends StatelessWidget {
  const KcPageProgressBar({super.key, required this.history, this.height = 3});

  final History history;
  final double height;

  @override
  Widget build(BuildContext context) {
    final maxPage = history.maxPage ?? 0;
    if (maxPage <= 0) return const SizedBox.shrink();
    final ratio = (history.page / maxPage).clamp(0.0, 1.0);
    return Semantics(
      label: "Read @p percent".tlParams({'p': (ratio * 100).round()}),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: context.colorScheme.onSurface.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(height / 2),
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: ratio,
          child: Container(
            decoration: BoxDecoration(
              color: kcAccentColor(context),
              borderRadius: BorderRadius.circular(height / 2),
            ),
          ),
        ),
      ),
    );
  }
}

/// 续读英雄卡 —— 历史页顶部的「最近在读」。主页英雄卡 + 立即阅读按钮的
/// 直系翻译：surfaceContainerLow 大圆角卡、左封面右信息、品牌红胶囊主按钮。
class KcContinueHero extends StatelessWidget {
  const KcContinueHero({
    super.key,
    required this.history,
    required this.onOpen,
  });

  final History history;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceXs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius22),
          boxShadow: kcClashCardShadow(context),
        ),
        child: Material(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(kcRadius22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.all(kcSpaceMd),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // 封面：12 圆角（kcCardRadius），与主页英雄卡一致。
                  Container(
                    width: 76,
                    height: 104,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(kcCardRadius),
                      color: cs.surfaceContainerHighest,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: kcHistoryCoverImage(history),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          history.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: kcFont15, // 15：介于正文与标题之间，走阶梯档不写算式
                            fontWeight: FontWeight.bold,
                            height: 1.25,
                          ),
                        ),
                        if (history.subtitle.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              history.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: kcCaption,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: kcSpace6, bottom: kcSpaceSm),
                          child: KcPageProgressBar(history: history),
                        ),
                        Material(
                          color: kcAccentColor(context),
                          borderRadius: BorderRadius.circular(kcPillRadius),
                          child: InkWell(
                            onTap: onOpen,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const KcIcon(
                                    Symbols.play_arrow_rounded,
                                    size: 16,
                                    color: kcOnAccentColor,
                                    filled: true,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    "Continue Reading".tl,
                                    style: TextStyle(
                                      fontSize: kcCaption,
                                      fontWeight: FontWeight.w600,
                                      color: kcOnAccentColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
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

/// 入口紧凑卡 —— 40dp 柔和圆角方块图标底座 + 标题/副标题 + 计数胶囊，
/// 收藏总览顶部用作「全部收藏」入口（方案 B 微调：压紧凑、图标柔和化）。
/// [highlight] 把图标底座染成品牌柔光底（[kcAccentSurface]），与分类页胶囊
/// 同源，AMOLED 下自动退化为中性灰。
class KcEntryBox extends StatelessWidget {
  const KcEntryBox({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    this.value,
    this.onTap,
    this.highlight = false,
  });

  final Widget icon;
  final String label;

  /// 标签下方的一行小字，用来交代右侧数字的口径（如「本地 · 3 文件夹」）。
  /// 为空时不留空行。
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(kcRadius16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kcSpaceMd,
              vertical: kcSpaceMd,
            ),
            child: Row(
              children: [
                // 柔和圆角方块图标底座：highlight（全部收藏）用品牌柔光底，
                // 不再用高饱和实心红块抢戏；AMOLED 下自动走中性灰。
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kcCardRadius),
                    color: highlight
                        ? kcAccentSurface(context, alpha: 0.14)
                        : cs.surfaceContainerHigh,
                  ),
                  child: Center(child: icon),
                ),
                const SizedBox(width: kcSpaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: subtitle == null ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: kcFont15,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                          color: cs.onSurface,
                        ),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcCaption,
                              height: 1.25,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (value != null) ...[
                  const SizedBox(width: kcSpaceSm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: kcSpaceSm + 1,
                      vertical: kcSpaceXs,
                    ),
                    constraints: const BoxConstraints(minWidth: 28),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(kcPillRadius),
                      border: Border.all(
                        color: kcHairlineColor(context),
                        width: kcHairline,
                      ),
                    ),
                    child: Text(
                      value!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 历史分组吸顶组头：胶囊样式（hairline 描边）+ 条数。
class KcGroupHeaderDelegate extends SliverPersistentHeaderDelegate {
  const KcGroupHeaderDelegate({required this.label, required this.count});

  final String label;
  final int count;

  static const double _height = 40;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final cs = context.colorScheme;
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(left: kcSpaceLg, right: kcSpaceLg),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kcPillRadius),
              border: Border.all(color: kcHairlineColor(context), width: kcHairline),
            ),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                      fontSize: kcCaption,
                      fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: kcCaption,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant KcGroupHeaderDelegate old) =>
      old.label != label || old.count != count;
}

/// 历史行 —— 方案 A 的紧凑 tile：小封面（底部内嵌页内进度条）+ 标题 /
/// 章节子题 / 进度 meta + 右侧相对时间。行高 ~80，替代原 152 的松散行。
class KcHistoryTile extends StatelessWidget {
  const KcHistoryTile({
    super.key,
    required this.history,
    required this.onTap,
    this.onLongPressed,
    this.menuOptions,
    this.selected = false,
    this.showSelectionFrame = false,
    this.timeLabel,
  });

  final History history;
  final VoidCallback onTap;
  final VoidCallback? onLongPressed;
  final List<MenuEntry>? menuOptions;
  final bool selected;

  /// 是否处于多选模式。
  ///
  /// true：每行独立卡片化 —— 四角 [kcCardRadius]、各自一圈描边（未选中发丝
  /// 线 / 选中 2dp 品牌色），选中项再叠底色与左上角勾标，与网格视图的
  /// `_SelectableComicCell` 同一套「每本单独边框」语言；false：维持原来的
  /// 通栏行，不加 margin 也不画边，正常阅读态零视觉变化。
  final bool showSelectionFrame;
  final String? timeLabel;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final chapter = history.ep >= 1
        ? "Chapter @ep".tlParams({'ep': history.ep})
        : '';
    final page = history.page >= 1
        ? "Page @page".tlParams({'page': history.page})
        : '';
    final meta = [chapter, page].where((s) => s.isNotEmpty).join(' · ');
    final framed = showSelectionFrame;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: framed
          ? const EdgeInsets.symmetric(
              horizontal: kcSpaceMd,
              vertical: kcSpaceXs,
            )
          : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: selected
            ? cs.secondaryContainer.withValues(alpha: 0.72)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(kcCardRadius),
        border: framed
            ? Border.all(
                color: selected
                    ? kcBrandAdaptive(context)
                    : kcHairlineColor(context),
                width: selected ? 2 : kcHairline,
              )
            : null,
      ),
      clipBehavior: framed ? Clip.antiAlias : Clip.none,
      child: Stack(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg, vertical: kcSpaceSm),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        Container(
                          width: 56,
                          height: 74,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(kcRadius8),
                            color: cs.surfaceContainerHighest,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: kcHistoryCoverImage(history),
                        ),
                        // 页内进度条压在封面底缘（替代原深色文字胶囊）。
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: KcPageProgressBar(history: history, height: 3),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            history.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcBody,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                          if (history.subtitle.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                history.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: kcCaption,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (meta.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: kcCaption,
                                  color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      timeLabel ?? '',
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                    if (menuOptions != null && menuOptions!.isNotEmpty)
                      _TileMenuButton(options: menuOptions!),
                  ],
                ),
              ),
            ),
          ),
          if (framed && selected)
            Positioned(
              top: kcSpace6,
              left: kcSpace6,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: kcAccentColor(context),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Icon(
                  Symbols.check_rounded,
                  size: 15,
                  color: kcOnAccentColor,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TileMenuButton extends StatelessWidget {
  const _TileMenuButton({required this.options});

  final List<MenuEntry> options;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: KcIcon(Symbols.more_vert_rounded, size: 18, color: context.colorScheme.onSurfaceVariant),
      tooltip: "More".tl,
      onPressed: () {
        final rb = context.findRenderObject() as RenderBox;
        showMenuX(context, rb.localToGlobal(Offset.zero), options);
      },
    );
  }
}
