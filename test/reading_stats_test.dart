import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/pages/reading_stats_page.dart';

void main() {
  final now = DateTime(2026, 12, 15, 20, 30);

  group('computeReadingActivity 阅读统计与连签计算', () {
    test('无历史记录时近 7 天全 0 且连签为 0', () {
      final result = computeReadingActivity(const [], now: now);
      expect(result.dailyCounts, [0, 0, 0, 0, 0, 0, 0]);
      expect(result.weekComics, 0);
      expect(result.streakDays, 0);
    });

    test('今天有阅读且连续 3 天时连签为 3', () {
      final times = [
        DateTime(2026, 12, 15, 9, 0),
        DateTime(2026, 12, 15, 18, 0), // 同一天读两本
        DateTime(2026, 12, 14, 22, 0),
        DateTime(2026, 12, 13, 12, 0),
      ];
      final result = computeReadingActivity(times, now: now);
      expect(result.dailyCounts, [0, 0, 0, 0, 1, 1, 2]);
      expect(result.weekComics, 4);
      expect(result.streakDays, 3);
    });

    test('今天尚未阅读但昨天与前天连续阅读时保留连签天数', () {
      final times = [
        DateTime(2026, 12, 14, 21, 0),
        DateTime(2026, 12, 13, 10, 0),
      ];
      final result = computeReadingActivity(times, now: now);
      expect(result.dailyCounts, [0, 0, 0, 0, 1, 1, 0]);
      expect(result.weekComics, 2);
      expect(result.streakDays, 2);
    });

    test('中间断签一天后正确截断连签', () {
      final times = [
        DateTime(2026, 12, 15, 10, 0),
        // 12 月 14 日缺席
        DateTime(2026, 12, 13, 10, 0),
        DateTime(2026, 12, 12, 10, 0),
      ];
      final result = computeReadingActivity(times, now: now);
      expect(result.streakDays, 1);
      expect(result.weekComics, 3);
    });

    test('超过 7 天的记录不计入本周统计但仍参与连续阅读连签', () {
      // 从今天起连续 9 天每天读 1 本
      final times = List.generate(
        9,
        (i) => DateTime(2026, 12, 15 - i, 12, 0),
      );
      final result = computeReadingActivity(times, now: now);
      expect(result.dailyCounts, [1, 1, 1, 1, 1, 1, 1]);
      expect(result.weekComics, 7);
      expect(result.streakDays, 9);
    });
  });
}
