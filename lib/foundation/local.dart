import 'dart:convert';
import 'dart:isolate';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show ChangeNotifier;
import 'package:flutter_saf/flutter_saf.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/favorites.dart';

import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/network/download.dart';
import 'package:kong_comic/pages/reader/reader.dart';
import 'package:kong_comic/utils/dir_copy.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:path/path.dart' as p;

import 'app.dart';
import 'appdata.dart';
import 'history.dart';

part 'local_models.dart';
part 'local_storage.dart';
part 'local_downloads.dart';

class LocalManager with ChangeNotifier {
  static LocalManager? _instance;

  LocalManager._();

  factory LocalManager() {
    return _instance ??= LocalManager._();
  }

  /// Mutex lock for saveCurrentDownloadingTasks to prevent concurrent writes
  Completer? _saveTasksLock;

  late Database _db;

  /// path to the directory where all the comics are stored
  late String path;

  Directory get directory => Directory(path);

  /// True while a storage migration ([setNewPath]) is running.
  ///
  /// The migration is "copy to new path -> wipe old path -> switch path", so
  /// anything written into the storage directory in between can be silently
  /// lost. Downloads (which run in the background) and imports must not touch
  /// the directory while this is true.
  bool _isMigrating = false;

  bool get isMigrating => _isMigrating;

  /// 上次启动检测到「存储目录不可用、已临时切换」的记录；正常启动为 null。
  ///
  /// 只在用户明确处理（切回原目录 / 另选目录 / 忽略）后清除，**不会**因为
  /// 重启后新目录可用就自动消失 —— 否则用户永远看不到这条提示，也就无从找回
  /// 留在原目录里的文件。
  LocalPathFallback? _pendingFallback;

  LocalPathFallback? get pendingPathFallback => _pendingFallback;

  /// 标记文件名，存放在 App.dataPath（随 App 数据一起消失，不参与 WebDAV 同步）。
  static const _pathFallbackFile = 'local_path_invalid';

  /// 公共（共享）外部存储根，例如 `/storage/emulated/0`。
  ///
  /// 由原生 `Environment.getExternalStorageDirectory()` 提供；不可用时返回
  /// null，调用方自行回退到 app 专属目录。
  static Future<String?> publicStorageRoot() async {
    if (!App.isAndroid) return null;
    try {
      final path = await const MethodChannel(
        'kong_comic/method_channel',
      ).invokeMethod<String?>('getPublicStorageRoot');
      if (path != null && path.isNotEmpty) return path;
    } catch (e) {
      Log.warning("IO", "Failed to read public storage root: $e");
    }
    return null;
  }

  /// 是否已获得「所有文件访问」(MANAGE_EXTERNAL_STORAGE)。
  ///
  /// 这个权限只在 Manifest 里声明过，**从未在运行时申请**，所以默认必然是未授予。
  /// 用它把 Download/Comic 探测「门」起来：未授予就直接用 app 专属目录，不再出现
  /// 「探测失败 → 静默回退」这种用户看不见的分支。
  /// Android 10 及以下没有这个权限模型，按已授予处理（那时走 WRITE_EXTERNAL_STORAGE）。
  static Future<bool> hasAllFilesAccess() async {
    if (!App.isAndroid) return false;
    try {
      return await const MethodChannel(
            'kong_comic/method_channel',
          ).invokeMethod<bool>('hasAllFilesAccess') ??
          false;
    } catch (e) {
      Log.warning("IO", "Failed to query all-files access: $e");
      return false;
    }
  }

  /// 申请旧版（Android 10 及以下）的存储写入权限。
  ///
  /// 这个权限只在 Manifest 里声明过、从未在运行时申请，于是老设备上
  /// [hasAllFilesAccess] 恒为 false —— 公共 Download/Comic 永远探测不成功。
  /// Android 11+ 没有这个权限模型（写公共目录只认「所有文件访问」，开关只存在
  /// 于系统设置页），这里返回 false，由调用方跳 [openAllFilesAccessSettings]。
  static Future<bool> requestStoragePermission() async {
    if (!App.isAndroid) return false;
    try {
      return await const MethodChannel(
            'kong_comic/method_channel',
          ).invokeMethod<bool>('requestStoragePermission') ??
          false;
    } catch (e) {
      Log.warning("IO", "Failed to request storage permission: $e");
      return false;
    }
  }

  /// 打开系统的「所有文件访问」设置页，由用户自己决定是否授予。
  ///
  /// 返回是否真的跳转成功。原生侧会按「本应用专属页 → 全部应用列表 → 应用
  /// 详情」逐级降级，全都打不开时返回 false —— 此时界面必须给出提示，否则
  /// 用户点完按钮只会看到「什么都没发生」。
  static Future<bool> openAllFilesAccessSettings() async {
    if (!App.isAndroid) return false;
    try {
      return await const MethodChannel(
            'kong_comic/method_channel',
          ).invokeMethod<bool>('openAllFilesAccessSettings') ??
          false;
    } catch (e) {
      Log.error("IO", "Failed to open all-files access settings: $e", null);
      return false;
    }
  }

  Future<void> init() async {
    _db = App.openAppDatabase('local.db');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS comics (
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL,
        tags TEXT NOT NULL,
        directory TEXT NOT NULL,
        chapters TEXT NOT NULL,
        cover TEXT NOT NULL,
        comic_type INTEGER NOT NULL,
        downloadedChapters TEXT NOT NULL,
        created_at INTEGER,
        PRIMARY KEY (id, comic_type)
      );
    ''');
    // Performance: add indexes for high-frequency query columns
    _db.execute(
      'CREATE INDEX IF NOT EXISTS idx_comics_type ON comics(comic_type);',
    );
    _db.execute(
      'CREATE INDEX IF NOT EXISTS idx_comics_directory ON comics(directory);',
    );
    _db.execute(
      'CREATE INDEX IF NOT EXISTS idx_comics_title ON comics(title);',
    );
    await _loadPathFallback();
    if (File(FilePath.join(App.dataPath, 'local_path')).existsSync()) {
      path = File(FilePath.join(App.dataPath, 'local_path')).readAsStringSync();
      // SAF 标识必须先折算，否则下面所有目录探测都会失败（见 _asPlainPath）。
      path = await _asPlainPath(path);
    } else {
      path = await findDefaultPath();
    }
    // 上次记下「目录失效」的原目录，如果现在又能写了，直接恢复：这次启动就
    // 把漫画找回来，不留提示。
    final recovered = await _restoreOriginalPathIfUsable();
    if (!recovered) {
      // 顺序很重要：先判「目录还在不在」，再判「写得进去吗」。
      // 若先走 canWrite（它内部会 create(recursive: true)），用户删掉的目录会被
      // 悄悄重建出来，校验于是通过、漫画列表却全是空壳 —— 正是「有数量、页面空」。
      if (!await _directoryExistsWithRetry()) {
        await _fallbackToDefaultPath(path, 'missing');
      } else {
        // 必须 await：校验失败时会把 path 改回默认路径，若不等待就往下走，
        // 落盘的会是被覆盖前的旧路径 —— 表现为「迁移成功后重启又变回原路径」。
        await _checkPathValidation();
      }
      try {
        if (!await directory.exists()) {
          await directory.create();
        }
      } catch (e, s) {
        Log.error("IO", "Failed to create local folder: $e", s);
      }
    }
    _checkNoMedia();
    // 只有当前目录真的可用（没有待处理回退）时才落盘。
    //
    // 之前这里无条件写入：一旦某次启动探测失败，`local_path` 就被换成临时
    // 目录，用户选定的目录永久丢失 —— 表现为「设置好存储路径，关掉应用再打开
    // 又变成不可用」，而且再也不会自愈。现在回退只作用于本次运行的 path，
    // `local_path` 保留用户的选择，下次启动还能重试。
    if (_pendingFallback == null) {
      try {
        // 必须 await：不 await 的话 Future 的失败会绕过 catch 被完全吞掉，
        // 用户设置的存储路径丢失后无处排查（对齐 1145 行同类错误的日志规范）。
        await File(
          FilePath.join(App.dataPath, 'local_path'),
        ).writeAsString(path);
      } catch (e, s) {
        Log.error("IO", "Failed to persist local_path: $e", s);
      }
    }
    await ComicSourceManager().ensureInit();
    restoreDownloadingTasks();
  }

  String findValidId(ComicType type) {
    final res = _db.select(
      '''
      SELECT id FROM comics WHERE comic_type = ?
      ORDER BY CAST(id AS INTEGER) DESC
      LIMIT 1;
      ''',
      [type.value],
    );
    if (res.isEmpty) {
      return '1';
    }
    return (int.parse(res.first.columnAt(0) as String) + 1).toString();
  }

  Future<void> add(LocalComic comic, [String? id]) async {
    var old = find(id ?? comic.id, comic.comicType);
    var downloaded = comic.downloadedChapters;
    if (old != null) {
      downloaded.addAll(old.downloadedChapters);
    }
    _db.execute(
      'INSERT OR REPLACE INTO comics VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);',
      [
        id ?? comic.id,
        comic.title,
        comic.subtitle,
        jsonEncode(comic.tags),
        comic.directory,
        jsonEncode(comic.chapters),
        comic.cover,
        comic.comicType.value,
        jsonEncode(downloaded),
        comic.createdAt.millisecondsSinceEpoch,
      ],
    );
    _notifyLibraryChanged();
  }

  void remove(String id, ComicType comicType) {
    _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
      id,
      comicType.value,
    ]);
    _notifyLibraryChanged();
  }

  void removeComic(LocalComic comic) {
    remove(comic.id, comic.comicType);
  }

  /// 本地漫画总数（COUNT 聚合查询，收藏总览「本地」入口卡徽标用；
  /// 比 [getComics] 全量拉行再数长度便宜得多）。
  int get totalComics {
    return _db.select('SELECT COUNT(*) FROM comics;').first.values.first as int;
  }

  List<LocalComic> getComics(LocalSortType sortType) {
    final orderBy = switch (sortType) {
      LocalSortType.name => 'title ASC',
      LocalSortType.timeAsc => 'created_at ASC',
      LocalSortType.timeDesc => 'created_at DESC',
    };
    var res = _db.select('''
      SELECT * FROM comics
      ORDER BY $orderBy;
    ''');
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  /// Paginated version of [getComics].
  /// Returns at most [limit] comics starting from [offset].
  List<LocalComic> getComicsPaginated(
    LocalSortType sortType, {
    required int limit,
    required int offset,
  }) {
    final orderBy = switch (sortType) {
      LocalSortType.name => 'title ASC',
      LocalSortType.timeAsc => 'created_at ASC',
      LocalSortType.timeDesc => 'created_at DESC',
    };
    var res = _db.select(
      '''
      SELECT * FROM comics
      ORDER BY $orderBy
      LIMIT ? OFFSET ?;
    ''',
      [limit, offset],
    );
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  /// Total number of local comics.
  int getComicCount() {
    var res = _db.select('SELECT COUNT(*) as cnt FROM comics;');
    return res.first['cnt'] as int;
  }

  LocalComic? find(String id, ComicType comicType) {
    final res = _db.select(
      'SELECT * FROM comics WHERE id = ? AND comic_type = ?;',
      [id, comicType.value],
    );
    if (res.isEmpty) {
      return null;
    }
    return LocalComic.fromRow(res.first);
  }

  /// Look up a local comic by its `directory` field. Used to deduplicate
  /// imports — re-importing a file at the same path should not produce a
  /// second row in the database.
  LocalComic? findByDirectory(String directory) {
    if (directory.isEmpty) return null;
    final res = _db.select(
      'SELECT * FROM comics WHERE directory = ? AND comic_type = ? LIMIT 1;',
      [directory, ComicType.local.value],
    );
    if (res.isEmpty) {
      return null;
    }
    return LocalComic.fromRow(res.first);
  }

  @override
  void dispose() {
    // 先关库再 super.dispose()：ChangeNotifier.dispose 之后不允许再 notifyListeners，
    // 而关库期间若触发任何回调都属于越界操作。
    _db.close();
    super.dispose();
  }

  List<LocalComic> getRecent() {
    final res = _db.select('''
      SELECT * FROM comics
      ORDER BY created_at DESC
      LIMIT 20;
    ''');
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  int get count {
    final res = _db.select('''
      SELECT COUNT(*) FROM comics;
    ''');
    return res.first.columnAt(0) as int;
  }

  LocalComic? findByName(String name) {
    final res = _db.select(
      '''
      SELECT * FROM comics
      WHERE title = ? OR directory = ?
      LIMIT 1;
    ''',
      [name, name],
    );
    if (res.isEmpty) {
      return null;
    }
    return LocalComic.fromRow(res.first);
  }

  List<LocalComic> search(String keyword) {
    // Support search prefixes: src:xxx, id:xxx
    if (keyword.startsWith('src:')) {
      var sourceKey = keyword.substring(4);
      final res = _db.select(
        '''
        SELECT * FROM comics
        WHERE comic_type = ?
        ORDER BY created_at DESC;
      ''',
        [sourceKey.hashCode],
      );
      return res.map((row) => LocalComic.fromRow(row)).toList();
    }
    if (keyword.startsWith('id:')) {
      var comicId = keyword.substring(3);
      final res = _db.select(
        '''
        SELECT * FROM comics
        WHERE id = ?
        ORDER BY created_at DESC;
      ''',
        [comicId],
      );
      return res.map((row) => LocalComic.fromRow(row)).toList();
    }
    final res = _db.select(
      '''
      SELECT * FROM comics
      WHERE title LIKE ? OR tags LIKE ? OR subtitle LIKE ?
      ORDER BY created_at DESC;
    ''',
      ['%$keyword%', '%$keyword%', '%$keyword%'],
    );
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  /// Paginated version of [search].
  List<LocalComic> searchPaginated(
    String keyword, {
    required int limit,
    required int offset,
  }) {
    final res = _db.select(
      '''
      SELECT * FROM comics
      WHERE title LIKE ? OR tags LIKE ? OR subtitle LIKE ?
      ORDER BY created_at DESC
      LIMIT ? OFFSET ?;
    ''',
      ['%$keyword%', '%$keyword%', '%$keyword%', limit, offset],
    );
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  /// Count of comics matching the search keyword.
  int searchCount(String keyword) {
    final res = _db.select(
      '''
      SELECT COUNT(*) as cnt FROM comics
      WHERE title LIKE ? OR tags LIKE ? OR subtitle LIKE ?;
    ''',
      ['%$keyword%', '%$keyword%', '%$keyword%'],
    );
    return res.first['cnt'] as int;
  }

  /// 在后台 Isolate 枚举并按天然序排列章节图片，避免打开数百页单行本时阻塞转场动画。
  static List<String> _listLocalImagesSync(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return const <String>[];
    final files = <File>[];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is File) {
        final name = p.basename(entity.path);
        if (name.startsWith('cover.') || name.startsWith('.')) {
          continue;
        }
        files.add(entity);
      }
    }
    files.sort((a, b) => compareNatural(p.basename(a.path), p.basename(b.path)));
    return files.map((e) => "file://${e.path}").toList();
  }

  Future<List<String>> getImages(String id, ComicType type, Object ep) async {
    if (ep is! String && ep is! int) {
      throw "Invalid page".tl;
    }
    var comic = find(id, type) ?? (throw "Local comic not found".tl);
    var dirPath = comic.baseDir;
    if (comic.hasChapters) {
      var cid = ep is int
          ? comic.chapters!.ids.elementAtOrNull(ep - 1)
          : (ep as String);
      if (cid == null) {
        throw "Chapter not found".tl;
      }
      cid = getChapterDirectoryName(cid);
      dirPath = FilePath.join(dirPath, cid);
    }
    if (!comic.isSafDirectory) {
      return Isolate.run(() => _listLocalImagesSync(dirPath));
    }
    var directory = Directory(dirPath);
    var files = <File>[];
    await for (var entity in directory.list()) {
      if (entity is File) {
        // Do not exclude comic.cover, since it may be the first page of the chapter.
        // A file with name starting with 'cover.' is not a comic page.
        if (entity.name.startsWith('cover.')) {
          continue;
        }
        //Hidden file in some file system
        if (entity.name.startsWith('.')) {
          continue;
        }
        files.add(entity);
      }
    }
    // 自然排序：文件名里的数字按数值比较，否则 "图_10" 会排在 "图_2" 前面，
    // 导致阅读顺序错乱（旧实现仅在文件名为纯数字时才按数值排）。
    files.sort((a, b) => compareNatural(a.name, b.name));
    return files.map((e) => "file://${e.path}").toList();
  }

  bool isDownloaded(
    String id,
    ComicType type, [
    int? ep,
    ComicChapters? chapters,
  ]) {
    var comic = find(id, type);
    if (comic == null) return false;
    if (comic.chapters == null || ep == null) return true;
    if (chapters != null) {
      if (comic.chapters?.length != chapters.length) {
        // update
        add(
          LocalComic(
            id: comic.id,
            title: comic.title,
            subtitle: comic.subtitle,
            tags: comic.tags,
            directory: comic.directory,
            chapters: chapters,
            cover: comic.cover,
            comicType: comic.comicType,
            downloadedChapters: comic.downloadedChapters,
            createdAt: comic.createdAt,
          ),
        );
      }
    }
    return comic.downloadedChapters.contains(
      (chapters ?? comic.chapters)!.ids.elementAtOrNull(ep - 1),
    );
  }

  List<DownloadTask> downloadingTasks = [];

  /// True right after [completeTask] ran, cleared by [removeTask].
  ///
  /// Lets the download notification tell "the queue finished" apart from
  /// "the user cancelled", since both end with an empty queue.
  bool lastTaskCompleted = false;

  int _libraryVersion = 0;

  /// 本地漫画列表版本号：仅在漫画增删改、存储目录切换或分类变更时自增，
  /// 下载队列的排队/暂停/取消不会触发自增，供书架页避开无意义的网格全刷。
  int get libraryVersion => _libraryVersion;

  /// 同 library 内的 extension 转发入口，避免直接调 `@protected` 的 [notifyListeners]。
  void _notify() => notifyListeners();

  /// 漫画列表或存储目录变更时通知监听者，并递增 [libraryVersion]。
  void _notifyLibraryChanged() {
    _libraryVersion++;
    notifyListeners();
  }

  /// Deletes the directories in a separate isolate to avoid blocking the UI thread.
  static void _deleteDirectories(List<Directory> directories) {
    Isolate.run(() async {
      await SAFTaskWorker().init();
      for (var dir in directories) {
        try {
          if (dir.existsSync()) {
            await dir.delete(recursive: true);
          }
        } catch (e) {
          continue;
        }
      }
    });
  }

  static String getChapterDirectoryName(String name) {
    var builder = StringBuffer();
    for (var i = 0; i < name.length; i++) {
      var char = name[i];
      if (char == '/' ||
          char == '\\' ||
          char == ':' ||
          char == '*' ||
          char == '?' ||
          char == '"' ||
          char == '<' ||
          char == '>' ||
          char == '|') {
        builder.write('_');
      } else {
        builder.write(char);
      }
    }
    return builder.toString();
  }
}
