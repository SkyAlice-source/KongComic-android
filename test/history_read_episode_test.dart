import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/history.dart';

History _makeHistory({
  String id = 'comic-1',
  Set<String>? readEpisode,
  int ep = 1,
  int page = 1,
}) {
  return History.fromMap({
    'type': ComicType.local.value,
    'time': DateTime(2026, 1, 1).millisecondsSinceEpoch,
    'title': 'Sample Comic',
    'subtitle': 'Author',
    'cover': '',
    'ep': ep,
    'page': page,
    'id': id,
    'readEpisode': readEpisode?.toList(),
    'max_page': 20,
  });
}

void main() {
  group('History.isEpisodeRead', () {
    test('普通章节按字符串 1-based 编号判定已读与未读', () {
      final history = _makeHistory(readEpisode: {'1', '3', '12'});

      expect(history.isEpisodeRead(1), isTrue);
      expect(history.isEpisodeRead(3), isTrue);
      expect(history.isEpisodeRead(12), isTrue);
      expect(history.isEpisodeRead(2), isFalse);
      expect(history.isEpisodeRead(0), isFalse);
    });

    test('分组章节支持 group-episode 与扁平编号两种历史格式', () {
      final history = _makeHistory(readEpisode: {'2-4', '9'});

      expect(
        history.isEpisodeRead(15, group: 2, groupEpisode: 4),
        isTrue,
        reason: '命中分组编号 2-4',
      );
      expect(
        history.isEpisodeRead(9, group: 1, groupEpisode: 9),
        isTrue,
        reason: '兼容旧版扁平编号 9',
      );
      expect(
        history.isEpisodeRead(10, group: 2, groupEpisode: 5),
        isFalse,
      );
    });

    test('readEpisode 为空或缺失时不会抛错且全为未读', () {
      final history = _makeHistory(readEpisode: null);

      expect(history.readEpisode, isEmpty);
      expect(history.isEpisodeRead(1), isFalse);
      expect(history.isEpisodeRead(1, group: 1, groupEpisode: 1), isFalse);
    });
  });

  group('History 模型相等性', () {
    test('同一 id 与 type 判定相等，不同 id 不相等', () {
      final a = _makeHistory(id: 'c1', ep: 1);
      final b = _makeHistory(id: 'c1', ep: 5);
      final c = _makeHistory(id: 'c2', ep: 1);

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
