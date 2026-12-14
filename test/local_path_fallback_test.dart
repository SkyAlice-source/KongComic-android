import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/foundation/local.dart';

void main() {
  group('LocalPathFallback 序列化与僵尸记录过滤', () {
    test('合法记录可完整往返序列化', () {
      final original = LocalPathFallback(
        originalPath: '/storage/emulated/0/Comics',
        fallbackPath: '/data/user/0/app/files/local',
        reason: 'permission_denied',
        time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );

      final parsed = LocalPathFallback.fromJson(original.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.originalPath, original.originalPath);
      expect(parsed.fallbackPath, original.fallbackPath);
      expect(parsed.reason, 'permission_denied');
      expect(parsed.time, original.time);
    });

    test('originalPath 或 fallbackPath 为空/纯空白时丢弃，防止僵尸提示', () {
      final base = {
        'originalPath': '/a/b',
        'fallbackPath': '/c/d',
        'reason': 'missing',
        'time': 1700000000000,
      };

      expect(
        LocalPathFallback.fromJson({...base, 'originalPath': ''}),
        isNull,
      );
      expect(
        LocalPathFallback.fromJson({...base, 'originalPath': '   '}),
        isNull,
      );
      expect(
        LocalPathFallback.fromJson({...base, 'fallbackPath': ''}),
        isNull,
      );
      expect(
        LocalPathFallback.fromJson({...base, 'fallbackPath': ' \t '}),
        isNull,
      );
    });

    test('非法类型、缺失关键字段返回 null，不抛异常', () {
      expect(LocalPathFallback.fromJson(null), isNull);
      expect(LocalPathFallback.fromJson('not-a-map'), isNull);
      expect(LocalPathFallback.fromJson(<String, dynamic>{}), isNull);
      expect(
        LocalPathFallback.fromJson({
          'originalPath': '/a',
          'fallbackPath': '/b',
          'time': 'bad-timestamp',
        }),
        isNull,
      );
    });

    test('缺少 reason 时回退为 unknown', () {
      final parsed = LocalPathFallback.fromJson({
        'originalPath': ' /a/b ',
        'fallbackPath': ' /c/d ',
        'time': 1700000000000,
      });

      expect(parsed, isNotNull);
      expect(parsed!.originalPath, '/a/b');
      expect(parsed.fallbackPath, '/c/d');
      expect(parsed.reason, 'unknown');
    });
  });
}
