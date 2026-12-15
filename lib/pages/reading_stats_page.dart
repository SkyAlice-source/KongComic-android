import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/utils/translations.dart';

/// 阅读统计页：基于本机 `history.db`、收藏库与本地书架即时聚合阅读概览、
/// 近 7 天活跃趋势与常看漫画源分布，零外部依赖。
class ReadingStatsPage extends StatelessWidget {
  const ReadingStatsPage({super.key});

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

    // 近 7 天每天阅读的漫画数
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final dailyCounts = List<int>.filled(7, 0);
    for (final h in histories) {
      final d = DateTime(h.time.year, h.time.month, h.time.day);
      final diff = todayStart.difference(d).inDays;
      if (diff >= 0 && diff < 7) {
        dailyCounts[6 - diff]++;
      }
    }
    final maxDaily = dailyCounts.fold<int>(1, math.max);

    // 漫画源分布（Top 5）
    final sourceCounts = <String, int>{};
    for (final h in histories) {
      final key = h.type.sourceKey;
      final name = ComicSource.find(key)?.name ??
          (key == 'local' ? "Local".tl : key);
      sourceCounts[name] = (sourceCounts[name] ?? 0) + 1;
    }
    final topSources = sourceCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    Widget cardBox({required Widget child}) => Container(
      padding: const EdgeInsets.all(kcSpaceLg),
      decoration: BoxDecoration(
        color: kcTonalCard(context),
        borderRadius: BorderRadius.circular(kcRadius22),
        border: isDark
            ? Border.all(color: kcTonalBorder(context), width: kcHairline)
            : null,
        boxShadow: kcClashCardShadow(context),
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

    return Scaffold(
      appBar: Appbar(title: Text("Reading Statistics".tl)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          MediaQuery.paddingOf(context).bottom + kcSpaceLg,
        ),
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
                Text(
                  "Last 7 Days".tl,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: kcSpaceMd),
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
                                    child: FractionallySizedBox(
                                      heightFactor: (dailyCounts[i] / maxDaily)
                                          .clamp(0.08, 1.0),
                                      widthFactor: 0.6,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: dailyCounts[i] > 0
                                              ? kcBrandAdaptive(context)
                                              : cs.onSurface.withValues(
                                                  alpha: 0.08,
                                                ),
                                          borderRadius: BorderRadius.circular(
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
      ),
    );
  }
}
