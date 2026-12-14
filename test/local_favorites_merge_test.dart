import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:sqlite3/sqlite3.dart';

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

FavoriteItem _item(String id, String name, {ComicType? type}) => FavoriteItem(
  id: id,
  name: name,
  coverPath: 'cover_$id.jpg',
  author: 'Author $id',
  type: type ?? ComicType.local,
  tags: const ['tagA', 'tagB'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kongcomic_fav_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, (call) async {
      return tempDir.path;
    });
    App.dataPath = tempDir.path;
    App.cachePath = tempDir.path;
    await appdata.init();
    await LocalFavoritesManager().init();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    try {
      LocalFavoritesManager().close();
    } catch (_) {}
    // 等待异步 saveData 落盘完成后再删目录
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('LocalFavoritesManager SQLite 读写与去重', () {
    test('创建文件夹、添加/去重、重命名与跨夹计数 totalComics 准确', () {
      final mgr = LocalFavoritesManager();
      mgr.createFolder('Default');
      mgr.createFolder('Action');

      final c1 = _item('101', 'Comic One');
      final c2 = _item('102', 'Comic Two');

      expect(mgr.addComic('Default', c1), isTrue);
      // 同一夹重复添加返回 false
      expect(mgr.addComic('Default', c1), isFalse);
      expect(mgr.addComic('Default', c2), isTrue);
      // 同一本漫画加入第二个夹：夹内计数各自独立，但 totalComics 按 (id, type) 去重
      expect(mgr.addComic('Action', c1), isTrue);

      expect(mgr.folderComics('Default'), 2);
      expect(mgr.folderComics('Action'), 1);
      expect(mgr.totalComics, 2);
      expect(mgr.isExist('101', ComicType.local), isTrue);
      expect(mgr.isExist('999', ComicType.local), isFalse);

      mgr.rename('Action', 'Favorites');
      expect(mgr.existsFolder('Action'), isFalse);
      expect(mgr.existsFolder('Favorites'), isTrue);
      expect(mgr.folderComics('Favorites'), 1);
      expect(mgr.comicExists('Favorites', '101', ComicType.local), isTrue);
    });

    test('mergeFrom 合并远端备份库并保留 display_order 与 folder_order', () {
      final mgr = LocalFavoritesManager();
      mgr.createFolder('LocalOnly');
      mgr.addComic('LocalOnly', _item('1', 'Local Comic'), 10);

      // 构造一份独立的备份 SQLite 文件模拟 WebDAV 下载回来的远端库
      final backupPath = '${tempDir.path}${Platform.pathSeparator}backup.db';
      final backupDb = sqlite3.open(backupPath);
      try {
        backupDb.execute('''
          CREATE TABLE folder_order (
            folder_name TEXT PRIMARY KEY,
            order_value INT
          );
        ''');
        backupDb.execute('''
          CREATE TABLE folder_sync (
            folder_name TEXT PRIMARY KEY,
            source_key TEXT,
            source_folder TEXT
          );
        ''');
        backupDb.execute('''
          CREATE TABLE "RemoteShelf" (
            id TEXT,
            name TEXT,
            author TEXT,
            type INT,
            tags TEXT,
            cover_path TEXT,
            time TEXT,
            display_order INT
          );
        ''');
        backupDb.execute(
          "INSERT INTO folder_order VALUES ('LocalOnly', 99), ('RemoteShelf', 7);",
        );
        backupDb.execute(
          "INSERT INTO folder_sync VALUES ('RemoteShelf', 'baozimh', 'Fav');",
        );
        backupDb.execute('''
          INSERT INTO "RemoteShelf"
            (id, name, author, type, tags, cover_path, time, display_order)
          VALUES
            ('201', 'Second', 'A', ${ComicType.local.value}, 't1', 'c1', '2026-01-01 00:00:00', 20),
            ('202', 'First',  'B', ${ComicType.local.value}, 't2', 'c2', '2026-01-01 00:00:00', 5);
        ''');
      } finally {
        backupDb.close();
      }

      mgr.mergeFrom(backupPath);

      expect(mgr.existsFolder('LocalOnly'), isTrue);
      expect(mgr.existsFolder('RemoteShelf'), isTrue);
      expect(mgr.folderComics('RemoteShelf'), 2);
      expect(mgr.totalComics, 3);

      // 备份里的 display_order 必须保留（5 排在 20 之前，不被重写）
      final merged = mgr.getFolderComics('RemoteShelf');
      expect(merged.map((e) => e.id).toList(), ['202', '201']);
    });
  });
}
