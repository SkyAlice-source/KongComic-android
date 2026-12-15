import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/pages/migrate_comic_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => appdata.settings['theme_mode'] = 'system');
  tearDown(() => appdata.settings['theme_mode'] = 'system');

  FavoriteItem makeItem({
    required String id,
    required String name,
    required String sourceKey,
    String author = '',
  }) {
    return FavoriteItem(
      id: id,
      name: name,
      coverPath: '',
      author: author,
      type: ComicType.fromKey(sourceKey),
      tags: const [],
    );
  }

  group('filterFavoritesBySource 按源筛选收藏', () {
    test('仅保留目标漫画源的收藏条目', () {
      final items = [
        makeItem(id: '1', name: '作品 A', sourceKey: 'source_a', author: '作者甲'),
        makeItem(id: '2', name: '作品 B', sourceKey: 'source_b', author: '作者乙'),
        makeItem(id: '3', name: '作品 C', sourceKey: 'source_a', author: '作者丙'),
      ];

      final filtered = filterFavoritesBySource(items, 'source_a');
      expect(filtered.map((e) => e.id).toList(), ['1', '3']);
    });

    test('目标源无收藏时返回空列表', () {
      final items = [
        makeItem(id: '1', name: '作品 A', sourceKey: 'source_b'),
      ];
      expect(filterFavoritesBySource(items, 'source_a'), isEmpty);
    });
  });

  group('BatchMigrateSourcePage 按源批量迁移页', () {
    testWidgets('空收藏时展示空态文案', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: BatchMigrateSourcePage(
            sourceKey: 'source_empty',
            sourceName: '空源',
            itemsLoader: () => const [],
          ),
        ),
      );

      expect(find.text('Batch migrate favorites · 空源'), findsOneWidget);
      expect(find.text('No favorites in this source'), findsOneWidget);
    });

    testWidgets('仅渲染归属目标源的收藏列表条目', (tester) async {
      final sample = [
        makeItem(id: '1', name: '进击的巨人', sourceKey: 'source_a', author: '谏山创'),
        makeItem(id: '2', name: '其他源漫画', sourceKey: 'source_b', author: '其他作者'),
        makeItem(id: '3', name: '电锯人', sourceKey: 'source_a', author: '藤本树'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: BatchMigrateSourcePage(
            sourceKey: 'source_a',
            sourceName: '源A',
            itemsLoader: () => sample,
          ),
        ),
      );

      expect(find.text('进击的巨人'), findsOneWidget);
      expect(find.text('谏山创'), findsOneWidget);
      expect(find.text('电锯人'), findsOneWidget);
      expect(find.text('藤本树'), findsOneWidget);
      expect(find.text('其他源漫画'), findsNothing);
    });
  });
}
