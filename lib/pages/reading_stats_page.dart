import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/utils/translations.dart';

/// 以居中弹窗展示阅读统计（供主页顶栏快捷入口调用）。
Future<void> showReadingStatsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => ContentDialog(
      title: "Reading Statistics".tl,
      headerIcon: Symbols.bar_chart_rounded,
      contentPadding: ContentDialog.hPadding,
      content: const Padding(
        padding: EdgeInsets.only(top: kcSpaceSm),
        child: ReadingStatsContent(inDialog: true),
      ),
      // 确定走全站唯一的 KcPrimaryCta 撑满弹窗宽：原来这里是一颗右下角
      // 小号红色胶囊，成了主按钮的第三套样式，也和首页/详情的主 CTA 不同高。
      actions: [
        Expanded(
          child: KcPrimaryCta(
            label: "OK".tl,
            icon: Symbols.check_rounded,
            expand: true,
            onTap: () => Navigator.of(ctx).pop(),
          ),
        ),
      ],
    ),
  );
}

/// 阅读统计页：基于本机 `history.db`、收藏库与本地书架即时聚合阅读概览、
/// 近 7 天活跃趋势与常看漫画源分布，零外部依赖。
class ReadingStatsPage extends StatelessWidget {
  const ReadingStatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text("Reading Statistics".tl)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          MediaQuery.paddingOf(context).bottom + kcSpaceLg,
        ),
        children: const [ReadingStatsContent()],
      ),
    );
  }
}

/// 统计近 7 天每日阅读次数、本周阅读总数与连续阅读天数（连签）。
///
/// 宽容规则：若今天尚未阅读但昨天有记录，连签从昨天往前推算，不会在当天清零。
({List<int> dailyCounts, int weekComics, int streakDays})
computeReadingActivity(Iterable<DateTime> readTimes, {DateTime? now}) {
  final current = now ?? DateTime.now();
  // 统一用 UTC 日历日做「天数」运算：本地 DateTime 跨夏令时切换时一天只有
  // 23/25 小时，直接 difference().inDays 或 subtract(Duration(days: 1))
  // 会把昨天算成今天，连签也会在切换日断掉。
  DateTime dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day);
  DateTime prevDay(DateTime d) => DateTime.utc(d.year, d.month, d.day - 1);
  final todayStart = dayOf(current);
  final dailyCounts = List<int>.filled(7, 0);
  final activeDays = <DateTime>{};
  for (final time in readTimes) {
    final d = dayOf(time);
    activeDays.add(d);
    final diff = todayStart.difference(d).inDays;
    if (diff >= 0 && diff < 7) {
      dailyCounts[6 - diff]++;
    }
  }
  final weekComics = dailyCounts.fold<int>(0, (a, b) => a + b);
  var streakDays = 0;
  var cursor = activeDays.contains(todayStart)
      ? todayStart
      : prevDay(todayStart);
  while (activeDays.contains(cursor)) {
    streakDays++;
    cursor = prevDay(cursor);
  }
  return (
    dailyCounts: dailyCounts,
    weekComics: weekComics,
    streakDays: streakDays,
  );
}

/// 阅读统计内容体：复用于全屏页 [ReadingStatsPage] 与主页快捷弹窗 [showReadingStatsDialog]。
class ReadingStatsContent extends StatelessWidget {
  const ReadingStatsContent({super.key, this.inDialog = false});

  final bool inDialog;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final histories = HistoryManager().getAll();
    final totalComics = histories.length;
    final totalChapters = histories.fold<int>(
      0,
      (sum, h) => sum + math.max(h.readEpisode.length, h.ep > 0 ? 1 : 0),
    );
    final totalFavorites = LocalFavoritesManager().totalComics;
    final totalLocal = LocalManager().totalComics;

    // 近 7 天每天阅读的漫画数 + 连续阅读天数
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final activity = computeReadingActivity(
      histories.map((h) => h.time),
      now: now,
    );
    final dailyCounts = activity.dailyCounts;
    final weekComics = activity.weekComics;
    final streakDays = activity.streakDays;
    final maxDaily = dailyCounts.fold<int>(1, math.max);

    // 漫画源分布（Top 5）
    final sourceCounts = <String, int>{};
    for (final h in histories) {
      final key = h.type.sourceKey;
      final name =
          ComicSource.find(key)?.name ?? (key == 'local' ? "Local".tl : key);
      sourceCounts[name] = (sourceCounts[name] ?? 0) + 1;
    }
    final topSources = sourceCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final cardColor = inDialog
        ? cs.onSurface.withValues(alpha: isDark ? 0.06 : 0.04)
        : kcTonalCard(context);
    final cardPadding = inDialog ? kcSpaceMd : kcSpaceLg;

    Widget cardBox({required Widget child}) => Container(
      padding: EdgeInsets.all(cardPadding),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(inDialog ? kcRadius16 : kcRadius22),
        border: isDark
            ? Border.all(color: kcTonalBorder(context), width: kcHairline)
            : null,
        boxShadow: inDialog ? null : kcClashCardShadow(context),
      ),
      child: child,
    );

    Widget statTile(IconData icon, String value, String label) => cardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              KcIcon(icon, size: 20, color: kcBrandAdaptive(context)),
              const Spacer(),
              Text(
                value,
                style: TextStyle(
                  fontSize: kcTitleMain,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: kcSpaceSm),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: kcCaption, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: statTile(
                Symbols.menu_book_rounded,
                "$totalComics",
                "Comics Read".tl,
              ),
            ),
            const SizedBox(width: kcSpaceMd),
            Expanded(
              child: statTile(
                Symbols.auto_stories_rounded,
                "$totalChapters",
                "Chapters Read".tl,
              ),
            ),
          ],
        ),
        const SizedBox(height: kcSpaceMd),
        Row(
          children: [
            Expanded(
              child: statTile(
                Symbols.favorite_rounded,
                "$totalFavorites",
                "Favorites".tl,
              ),
            ),
            const SizedBox(width: kcSpaceMd),
            Expanded(
              child: statTile(
                Symbols.folder_rounded,
                "$totalLocal",
                "Local Comics".tl,
              ),
            ),
          ],
        ),
        const SizedBox(height: kcSpaceLg),
        cardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "Last 7 Days".tl,
                      style: TextStyle(
                        fontSize: kcBody,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  if (histories.isNotEmpty)
                    Text(
                      "@week this week · @streak d streak".tlParams({
                        'week': '$weekComics',
                        'streak': '$streakDays',
                      }),
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: kcSpaceMd),
              if (histories.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: kcSpaceLg),
                  child: Center(
                    child: Text(
                      "Start reading comics to see your reading trends here."
                          .tl,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 112,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: kcSpaceXs,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (dailyCounts[i] > 0)
                                  Text(
                                    "${dailyCounts[i]}",
                                    style: TextStyle(
                                      fontSize: kcCaption,
                                      color: cs.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: kcSpaceXs),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: dailyCounts[i] == 0
                                        // 0 值不再画一条与正值同形的灰色短柱（容易
                                        // 被读成「有一点阅读」），改用一个极淡的小
                                        // 圆点占位，保持基线对齐。
                                        ? Container(
                                            width: 5,
                                            height: 5,
                                            margin: const EdgeInsets.only(
                                              bottom: kcSpaceXs,
                                            ),
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: cs.onSurface.withValues(
                                                alpha: 0.14,
                                              ),
                                            ),
                                          )
                                        : FractionallySizedBox(
                                            heightFactor:
                                                (dailyCounts[i] / maxDaily)
                                                    .clamp(0.08, 1.0),
                                            widthFactor: 0.6,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                // 只有「今天」这根用强调色，历史几天
                                                // 退成中性灰：七根同红会分不清当下与
                                                // 过去，也不抢掉统计卡的层级。
                                                color: i == 6
                                                    ? kcBrandAdaptive(context)
                                                    : cs.onSurface.withValues(
                                                        alpha: 0.22,
                                                      ),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      kcRadius8,
                                                    ),
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: kcSpaceXs),
                                Text(
                                  "${todayStart.subtract(Duration(days: 6 - i)).month}/${todayStart.subtract(Duration(days: 6 - i)).day}",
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
                ),
            ],
          ),
        ),
        if (topSources.isNotEmpty) ...[
          const SizedBox(height: kcSpaceLg),
          cardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Top Sources".tl,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: kcSpaceMd),
                for (final entry in topSources.take(5)) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: kcBody,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        "${entry.value}",
                        style: TextStyle(
                          fontSize: kcCaption,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: kcSpaceXs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(kcPillRadius),
                    child: LinearProgressIndicator(
                      value: entry.value / topSources.first.value,
                      minHeight: 5,
                      color: kcBrandAdaptive(context),
                      backgroundColor: cs.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(height: kcSpaceSm),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
