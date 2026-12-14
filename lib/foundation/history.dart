import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show ChangeNotifier;
import 'package:sqlite3/sqlite3.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/image_provider/image_favorites_provider.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/utils/channel.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/translations.dart';

import 'app.dart';
import 'consts.dart';

part "image_favorites.dart";

typedef HistoryType = ComicType;

abstract mixin class HistoryMixin {
  String get title;

  String? get subTitle;

  String get cover;

  String get id;

  int? get maxPage => null;

  HistoryType get historyType;
}

class History implements Comic {
  HistoryType type;

  DateTime time;

  @override
  String title;

  @override
  String subtitle;

  @override
  String cover;

  /// index of chapters. 1-based.
  int ep;

  /// index of pages. 1-based.
  int page;

  /// index of chapter groups. 1-based.
  /// If [group] is not null, [ep] is the index of chapter in the group.
  int? group;

  @override
  String id;

  /// readEpisode is a set of episode numbers that have been read.
  /// For normal chapters, it is a set of chapter numbers.
  /// For grouped chapters, it is a set of strings in the format of "group_number-chapter_number".
  /// 1-based.
  Set<String> readEpisode;

  /// 判断某章节是否已读（1-based）。
  ///
  /// 普通章节直接查 `'$episode'`；分组章节兼容 `'$group-$groupEpisode'` 与
  /// 扁平索引 `'$episode'` 两种历史记录格式。统一收口避免调用方再误把 `int`
  /// 传给 `Set<String>.contains`。
  bool isEpisodeRead(int episode, {int? group, int? groupEpisode}) {
    if (group != null && groupEpisode != null) {
      if (readEpisode.contains('$group-$groupEpisode')) {
        return true;
      }
    }
    return readEpisode.contains('$episode');
  }

  @override
  int? maxPage;

  History.fromModel({
    required HistoryMixin model,
    required this.ep,
    required this.page,
    this.group,
    Set<String>? readChapters,
    DateTime? time,
  }) : type = model.historyType,
       title = model.title,
       subtitle = model.subTitle ?? '',
       cover = model.cover,
       id = model.id,
       readEpisode = readChapters ?? <String>{},
       time = time ?? DateTime.now();

  History.fromMap(Map<String, dynamic> map)
    : type = HistoryType(map["type"]),
      time = DateTime.fromMillisecondsSinceEpoch(map["time"]),
      title = map["title"],
      subtitle = map["subtitle"],
      cover = map["cover"],
      ep = map["ep"],
      page = map["page"],
      id = map["id"],
      readEpisode = Set<String>.from(
        (map["readEpisode"] as List<dynamic>?)?.toSet() ?? const <String>{},
      ),
      maxPage = map["max_page"];

  @override
  String toString() {
    return 'History{type: $type, time: $time, title: $title, subtitle: $subtitle, cover: $cover, ep: $ep, page: $page, id: $id}';
  }

  History.fromRow(Row row)
    : type = HistoryType(row["type"]),
      time = DateTime.fromMillisecondsSinceEpoch(
        // 表里这些列全部可空（旧版本备份 / 外部工具生成的 db 会带 NULL）。
        // 硬 cast 在导入含 NULL 行的备份后一进历史页就 TypeCastException。
        (row["time"] as int?) ?? 0,
      ),
      title = (row["title"] as String?) ?? '',
      subtitle = (row["subtitle"] as String?) ?? '',
      cover = (row["cover"] as String?) ?? '',
      ep = (row["ep"] as int?) ?? 1,
      page = (row["page"] as int?) ?? 1,
      id = row["id"],
      readEpisode = Set<String>.from(
        ((row["readEpisode"] as String?) ?? '')
            .split(',')
            .where((element) => element != ""),
      ),
      maxPage = row["max_page"],
      group = row["chapter_group"];

  @override
  bool operator ==(Object other) {
    return other is History && type == other.type && id == other.id;
  }

  @override
  int get hashCode => Object.hash(id, type);

  @override
  String get description {
    var res = "";
    if (group != null) {
      res += "${"Group @group".tlParams({"group": group!})} - ";
    }
    if (ep >= 1) {
      res += "Chapter @ep".tlParams({"ep": ep});
    }
    if (page >= 1) {
      if (ep >= 1) {
        res += " - ";
      }
      res += "Page @page".tlParams({"page": page});
    }
    return res;
  }

  @override
  String? get favoriteId => null;

  @override
  String? get language => null;

  @override
  String get sourceKey => type == ComicType.local
      ? 'local'
      : type.comicSource?.key ?? "Unknown:${type.value}";

  @override
  double? get stars => null;

  @override
  List<String>? get tags => null;

  @override
  Map<String, dynamic> toJson() {
    throw UnimplementedError();
  }
}

/// [HistoryManager.getAllBrief] 用的轻量行。
///
/// 为什么不直接复用 [History]：[History.fromRow] 会把 `readEpisode` 这个逗号串
/// 拆成 `Set<String>`（一部连载几百话就是几百个字符串），整表映射下来全是 UI
/// 线程上的分配。速搜（收藏 + 历史浮层）只需要标题/作者/封面/时间/章节号，
/// 既不读已读集合也不算分页进度，用这个结构可以跳过那部分开销。
class HistoryBrief {
  const HistoryBrief({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.time,
    required this.ep,
  });

  final String id;

  final HistoryType type;

  final String title;

  final String subtitle;

  final String cover;

  final DateTime time;

  /// 章节索引，1-based；未知时为 0。
  final int ep;

  String get sourceKey => type == ComicType.local
      ? 'local'
      : type.comicSource?.key ?? "Unknown:${type.value}";
}

class HistoryManager with ChangeNotifier {
  static HistoryManager? cache;

  HistoryManager.create();

  factory HistoryManager() =>
      cache == null ? (cache = HistoryManager.create()) : cache!;

  late Database _db;

  int get length =>
      _db.select("select count(*) from history;").first.columnAt(0) as int;

  /// Cache of history ids. Improve the performance of find operation.
  Map<String, bool>? _cachedHistoryIds;

  /// Cache records recently modified by the app. Improve the performance of listeners.
  final cachedHistories = <String, History>{};

  bool isInitialized = false;

  Future<void> init() async {
    if (isInitialized) {
      return;
    }
    _db = App.openAppDatabase('history.db');

    _db.execute("""
        create table if not exists history  (
          id text primary key,
          title text,
          subtitle text,
          cover text,
          time int,
          type int,
          ep int,
          page int,
          readEpisode text,
          max_page int,
          chapter_group int
        );
      """);

    // Performance: add indexes for high-frequency query columns
    _db.execute(
      "CREATE INDEX IF NOT EXISTS idx_history_time ON history(time);",
    );
    _db.execute(
      "CREATE INDEX IF NOT EXISTS idx_history_type ON history(type);",
    );

    var columns = _db.select("PRAGMA table_info(history);");
    if (!columns.any((element) => element["name"] == "chapter_group")) {
      _db.execute("alter table history add column chapter_group int;");
    }

    notifyListeners();
    ImageFavoriteManager().init();
    // 全量导入会删掉 history.db 再换文件，图片收藏表也跟着换。以前这里
    // 只 init 不 notify，图片收藏页会一直显示旧列表直到手动刷新或重启。
    ImageFavoriteManager().notifyListeners();
    isInitialized = true;
  }

  static const _insertHistorySql = """
        insert or replace into history (id, title, subtitle, cover, time, type, ep, page, readEpisode, max_page, chapter_group)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      """;

  Future<void> _addHistoryAsync(History newItem) {
    // Runs synchronously: Isolate.run with _db.handle is unsafe because the
    // Isolate's GC can call sqlite3_close_v2 on the shared pointer,
    // invalidating the main isolate's database connection.
    _db.execute(_insertHistorySql, [
      newItem.id,
      newItem.title,
      newItem.subtitle,
      newItem.cover,
      newItem.time.millisecondsSinceEpoch,
      newItem.type.value,
      newItem.ep,
      newItem.page,
      newItem.readEpisode.join(','),
      newItem.maxPage,
      newItem.group,
    ]);
    return Future.value();
  }

  bool _haveAsyncTask = false;

  /// Add history. Runs synchronously on the main isolate to avoid sharing
  /// the SQLite FFI pointer across isolates (which corrupts the DB).
  Future<void> addHistoryAsync(History newItem) async {
    while (_haveAsyncTask) {
      await Future.delayed(Duration(milliseconds: 20));
    }

    _haveAsyncTask = true;
    try {
      await _addHistoryAsync(newItem);
    } finally {
      // 磁盘满 / DB 被替换时 _addHistoryAsync 会抛：没有 finally，
      // _haveAsyncTask 永远为 true，之后每一次调用都在上面的 while 里
      // 无限等待 —— 阅读进度从此静默不再保存。
      _haveAsyncTask = false;
    }
    if (_cachedHistoryIds == null) {
      updateCache();
    } else {
      _cachedHistoryIds![newItem.id] = true;
    }
    cachedHistories[newItem.id] = newItem;
    if (cachedHistories.length > 20) {
      cachedHistories.remove(cachedHistories.keys.first);
    }
    notifyListeners();
  }

  /// add history. if exists, update time.
  ///
  /// This function would be called when user start reading.
  void addHistory(History newItem) {
    _db.execute(_insertHistorySql, [
      newItem.id,
      newItem.title,
      newItem.subtitle,
      newItem.cover,
      newItem.time.millisecondsSinceEpoch,
      newItem.type.value,
      newItem.ep,
      newItem.page,
      newItem.readEpisode.join(','),
      newItem.maxPage,
      newItem.group,
    ]);
    if (_cachedHistoryIds == null) {
      updateCache();
    } else {
      _cachedHistoryIds![newItem.id] = true;
    }
    cachedHistories[newItem.id] = newItem;
    if (cachedHistories.length > 20) {
      cachedHistories.remove(cachedHistories.keys.first);
    }
    notifyListeners();
  }

  void clearHistory() {
    _db.execute("delete from history;");
    updateCache();
    notifyListeners();
  }

  void clearUnfavoritedHistory() {
    _db.execute('BEGIN TRANSACTION;');
    try {
      final idAndTypes = _db.select("""
      select id, type from history;
    """);
      // Collect all (id, type) pairs to delete, then batch delete in one SQL.
      final toDelete = <String, Set<int>>{};
      for (var element in idAndTypes) {
        final id = element["id"] as String;
        final type = ComicType(element["type"] as int);
        if (!LocalFavoritesManager().isExist(id, type)) {
          toDelete.putIfAbsent(id, () => {}).add(type.value);
        }
      }
      if (toDelete.isNotEmpty) {
        // Build batch DELETE with parameterized VALUES.
        final args = <dynamic>[];
        final placeholders = <String>[];
        for (var entry in toDelete.entries) {
          for (var typeVal in entry.value) {
            args.add(entry.key);
            args.add(typeVal);
            placeholders.add('(?, ?)');
          }
        }
        _db.execute("""
        delete from history
        where (id, type) IN (VALUES ${placeholders.join(', ')});
      """, args);
      }
      _db.execute('COMMIT;');
    } catch (e) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
    updateCache();
    notifyListeners();
  }

  void remove(String id, ComicType type) async {
    _db.execute(
      """
      delete from history
      where id == ? and type == ?;
    """,
      [id, type.value],
    );
    updateCache();
    notifyListeners();
  }

  void updateCache() {
    _cachedHistoryIds = {};
    var res = _db.select("""
        select id from history;
      """);
    for (var element in res) {
      _cachedHistoryIds![element["id"] as String] = true;
    }
    for (var key in cachedHistories.keys.toList()) {
      if (!_cachedHistoryIds!.containsKey(key)) {
        cachedHistories.remove(key);
      }
    }
  }

  History? find(String id, ComicType type) {
    if (_cachedHistoryIds == null) {
      updateCache();
    }
    if (!_cachedHistoryIds!.containsKey(id)) {
      return null;
    }
    if (cachedHistories.containsKey(id)) {
      // LRU: move accessed item to the end (most recently used)
      var item = cachedHistories.remove(id)!;
      cachedHistories[id] = item;
      return item;
    }

    var res = _db.select(
      """
      select * from history
      where id == ? and type == ?;
    """,
      [id, type.value],
    );
    if (res.isEmpty) {
      return null;
    }
    final item = History.fromRow(res.first);
    if (cachedHistories.length >= 200) {
      cachedHistories.remove(cachedHistories.keys.first);
    }
    cachedHistories[id] = item;
    return item;
  }

  /// Merge history and image favorites from a backup database into the
  /// current database.
  ///
  /// - history: a row whose `id` already exists is only overwritten when the
  ///   backup's record is newer (larger `time`), so local reading progress is
  ///   never silently lost.
  /// - image_favorites: rows that don't already exist are inserted; existing
  ///   rows are left untouched.
  void mergeFrom(String backupDbPath) {
    _db.execute("ATTACH DATABASE ? AS backup", [backupDbPath]);
    try {
      // 列清单不能硬编码：chapter_group 是后期 ALTER TABLE 补的列，旧版本
      // 备份里没有 → `no such column` 让整个导入失败。按 backup.sqlite_master
      // 取交集，缺的列不参与合并（历史行仍按时间 newer-wins 合并其余列）。
      var backupHistoryCols = _db
          .select(
            "SELECT name FROM backup.sqlite_master "
            "WHERE type == 'table' AND name == 'history';",
          )
          .isEmpty
          ? const <String>[]
          : _db
                .select("PRAGMA backup.table_info(history)")
                .map((e) => e["name"] as String)
                .toList();
      var allCols = [
        "id",
        "title",
        "subtitle",
        "cover",
        "time",
        "type",
        "ep",
        "page",
        "readEpisode",
        "max_page",
        "chapter_group",
      ];
      var cols = allCols.where(backupHistoryCols.contains).toList();
      if (backupHistoryCols.isEmpty) {
        cols = ["id", "time", "type"];
      }
      if (cols.contains("id") && cols.contains("time") && cols.contains("type")) {
        var colList = cols.join(", ");
        var updates = cols
            .where((c) => c != "id")
            .map((c) => "$c = excluded.$c")
            .join(",\n          ");
        _db.execute("""
          INSERT INTO history ($colList)
          SELECT $colList
          FROM backup.history
          ON CONFLICT(id) DO UPDATE SET
          $updates
          WHERE excluded.time > history.time;
        """);
      }
      var backupTables = _db
          .select(
            "SELECT name FROM backup.sqlite_master WHERE type == 'table';",
          )
          .map((e) => e["name"] as String)
          .toList();
      if (backupTables.contains("image_favorites")) {
        // 不用 SELECT *：备份表列数少于当前 schema 时会抛
        // "N columns but M values were supplied"。按两表列交集显式拼列。
        var currentCols = _db
            .select("PRAGMA table_info(image_favorites)")
            .map((e) => e["name"] as String)
            .toList();
        var backupFavCols = _db
            .select("PRAGMA backup.table_info(image_favorites)")
            .map((e) => e["name"] as String)
            .toList();
        var favCols = currentCols.where(backupFavCols.contains).toList();
        if (favCols.isNotEmpty) {
          _db.execute(
            "INSERT OR IGNORE INTO image_favorites "
            "(${favCols.join(", ")}) "
            "SELECT ${favCols.join(", ")} FROM backup.image_favorites;",
          );
        }
      }
    } finally {
      _db.execute("DETACH DATABASE backup");
    }
    updateCache();
    notifyListeners();
    ImageFavoriteManager().notifyListeners();
  }

  /// Batch-query history records for multiple comic IDs in a single SQL query.
  /// Returns a Map keyed by comic id. Only includes IDs that have history.
  /// Also populates the LRU cache with the results.
  Map<String, History> findBatch(Iterable<String> ids) {
    if (_cachedHistoryIds == null) {
      updateCache();
    }
    // Filter to IDs that actually exist in history
    var validIds = ids
        .where((id) => _cachedHistoryIds!.containsKey(id))
        .toSet();
    if (validIds.isEmpty) return {};

    // Check LRU cache first, collect uncached IDs
    var result = <String, History>{};
    var uncachedIds = <String>[];
    for (var id in validIds) {
      if (cachedHistories.containsKey(id)) {
        // LRU: move accessed item to the end (most recently used)
        var item = cachedHistories.remove(id)!;
        cachedHistories[id] = item;
        result[id] = item;
      } else {
        uncachedIds.add(id);
      }
    }

    // Batch query all uncached IDs in one SQL statement
    if (uncachedIds.isNotEmpty) {
      var placeholders = List.filled(uncachedIds.length, '?').join(',');
      var res = _db.select("""
        select * from history
        where id in ($placeholders);
      """, uncachedIds);
      for (var row in res) {
        var h = History.fromRow(row);
        result[h.id] = h;
        cachedHistories[h.id] = h;
        if (cachedHistories.length > 20) {
          cachedHistories.remove(cachedHistories.keys.first);
        }
      }
    }

    return result;
  }

  List<History> getAll() {
    var res = _db.select("""
      select * from history
      order by time DESC;
    """);
    return res.map((element) => History.fromRow(element)).toList();
  }

  /// 轻量版 [getAll]：只取速搜用得到的列，不做 `readEpisode` 解析。
  ///
  /// 排序仍走 `time` 索引，与 [getAll] 语义一致（最近阅读在前）。
  List<HistoryBrief> getAllBrief() {
    var res = _db.select("""
      select id, title, subtitle, cover, time, type, ep from history
      order by time DESC;
    """);
    return res
        .map(
          (e) => HistoryBrief(
            id: e['id'] as String,
            type: HistoryType(e['type'] as int),
            title: (e['title'] as String?) ?? '',
            subtitle: (e['subtitle'] as String?) ?? '',
            cover: (e['cover'] as String?) ?? '',
            time: DateTime.fromMillisecondsSinceEpoch(e['time'] as int),
            ep: (e['ep'] as int?) ?? 0,
          ),
        )
        .toList();
  }

  /// Paginated version of [getAll].
  List<History> getAllPaginated({
    required int limit,
    required int offset,
    String? timeFilter,
  }) {
    // 时间筛选（毫秒时间戳比较）：
    // all=全部 / today=今天 / 7d=近 7 天 / 30d=近 30 天 / earlier=30 天前
    var where = '';
    var args = <Object>[];
    final now = DateTime.now();
    switch (timeFilter) {
      case 'today':
        final start = DateTime(
          now.year,
          now.month,
          now.day,
        ).millisecondsSinceEpoch;
        where = 'where time >= ?';
        args.add(start);
      case '7d':
        where = 'where time >= ?';
        args.add(now.subtract(const Duration(days: 7)).millisecondsSinceEpoch);
      case '30d':
        where = 'where time >= ?';
        args.add(now.subtract(const Duration(days: 30)).millisecondsSinceEpoch);
      case 'earlier':
        where = 'where time < ?';
        args.add(now.subtract(const Duration(days: 30)).millisecondsSinceEpoch);
    }
    args.addAll([limit, offset]);
    var res = _db.select("""
      select * from history
      $where
      order by time DESC
      LIMIT ? OFFSET ?;
    """, args);
    return res.map((element) => History.fromRow(element)).toList();
  }

  /// 按关键词分页搜索历史记录（标题/副标题匹配，时间倒序）。
  List<History> searchPaginated(
    String keyword, {
    required int limit,
    required int offset,
  }) {
    final pattern = _likePattern(keyword);
    var res = _db.select(
      """
      select * from history
      where title like ? escape '\\'
        or subtitle like ? escape '\\'
      order by time DESC
      LIMIT ? OFFSET ?;
    """,
      [pattern, pattern, limit, offset],
    );
    return res.map((element) => History.fromRow(element)).toList();
  }

  /// 转义 LIKE 通配符并包上 %：否则搜 "50% OFF" 会变成 `50<任意串> OFF`，
  /// 搜出大量无关记录，searchCount 与实际列表也不一致。
  static String _likePattern(String keyword) {
    final escaped = keyword
        .replaceAll('\\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    return '%$escaped%';
  }

  /// 搜索历史记录的总数。
  int searchCount(String keyword) {
    final pattern = _likePattern(keyword);
    var res = _db.select(
      """
      select COUNT(*) as cnt from history
      where title like ? escape '\\' or subtitle like ? escape '\\';
    """,
      [pattern, pattern],
    );
    return res.first['cnt'] as int;
  }

  /// Total number of history records.
  int getHistoryCount() {
    var res = _db.select('SELECT COUNT(*) as cnt FROM history;');
    return res.first['cnt'] as int;
  }

  /// 获取最近阅读的漫画
  List<History> getRecent() {
    var res = _db.select("""
      select * from history
      order by time DESC
      limit 20;
    """);
    return res.map((element) => History.fromRow(element)).toList();
  }

  /// 获取历史记录的数量
  int count() {
    var res = _db.select("""
      select count(*) from history;
    """);
    return res.first.columnAt(0) as int;
  }

  void close() {
    isInitialized = false;
    _db.close();
    // DB 会被整包替换：不清缓存的话 find() 仍按旧的 _cachedHistoryIds
    // 判存在性，新导入的记录被判「不存在」，已删掉的记录还会返回旧对象。
    _cachedHistoryIds = null;
    cachedHistories.clear();
  }

  void batchDeleteHistories(List<ComicID> histories) {
    if (histories.isEmpty) return;
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (var history in histories) {
        _db.execute(
          """
          delete from history
          where id == ? and type == ?;
        """,
          [history.id, history.type.value],
        );
      }
      _db.execute('COMMIT;');
    } catch (e) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
    updateCache();
    notifyListeners();
  }

  /// Refresh history info from comic source.
  /// Fetches the latest cover, title and subtitle from the source.
  /// Keeps the reading progress (ep, page, etc.).
  Future<bool> refreshHistoryInfo(History history) async {
    if (history.sourceKey == 'local') {
      // Local comics don't need refresh
      return false;
    }

    return await _refreshSingleHistory(history);
  }

  /// Internal method to refresh a single history
  /// Retries up to 3 times on failure with 2 second delay between retries
  Future<bool> _refreshSingleHistory(History history) async {
    var comicSource = ComicSource.find(history.sourceKey);
    if (comicSource == null || comicSource.loadComicInfo == null) {
      return false;
    }

    int retries = 3;
    while (true) {
      try {
        var res = await comicSource.loadComicInfo!(history.id);
        if (res.error) {
          await Future.delayed(const Duration(seconds: 2));
          retries--;
          if (retries == 0) {
            return false;
          }
          continue;
        }

        var comicDetails = res.data;
        // Update history info while keeping reading progress
        var updatedHistory = History.fromMap({
          'type': history.type.value,
          'time': history.time.millisecondsSinceEpoch,
          'title': comicDetails.title,
          'subtitle': comicDetails.subTitle ?? '',
          'cover': comicDetails.cover,
          'ep': history.ep,
          'page': history.page,
          'id': history.id,
          'readEpisode': history.readEpisode.toList(),
          'max_page': history.maxPage,
        });
        updatedHistory.group = history.group;

        addHistory(updatedHistory);
        return true;
      } catch (e, s) {
        Log.error("History", "Exception while refreshing history info: $e\n$s");
        await Future.delayed(const Duration(seconds: 2));
        retries--;
        if (retries == 0) {
          return false;
        }
      }
    }
  }

  /// Refresh all histories from comic sources.
  /// Returns a stream with progress updates.
  /// From e0ea449c.
  Stream<RefreshProgress> refreshAllHistoriesStream() {
    var controller = StreamController<RefreshProgress>();
    _refreshAllHistoriesBase(controller);
    return controller.stream;
  }

  void _refreshAllHistoriesBase(
    StreamController<RefreshProgress> controller,
  ) async {
    var histories = getAll();
    int total = histories.length;
    int current = 0;
    int success = 0;
    int failed = 0;
    int skipped = 0;

    controller.add(RefreshProgress(total, current, success, failed, skipped));

    var historiesToRefresh = <History>[];
    for (var history in histories) {
      if (history.sourceKey == 'local') {
        skipped++;
        current++;
        controller.add(
          RefreshProgress(total, current, success, failed, skipped),
        );
        continue;
      }
      historiesToRefresh.add(history);
    }

    total = historiesToRefresh.length;
    current = 0;
    controller.add(RefreshProgress(total, current, success, failed, skipped));

    var channel = Channel<History>(10);

    () async {
      var c = 0;
      for (var history in historiesToRefresh) {
        await channel.push(history);
        c++;
        if (c % 5 == 0) {
          var delay = c % 100 + 1;
          if (delay > 10) {
            delay = 10;
          }
          await Future.delayed(Duration(seconds: delay));
        }
      }
      channel.close();
    }();

    var updateFutures = <Future>[];
    for (var i = 0; i < 5; i++) {
      var f = () async {
        while (true) {
          var history = await channel.pop();
          if (history == null) {
            break;
          }
          var result = await _refreshSingleHistory(history);
          current++;
          if (result) {
            success++;
          } else {
            failed++;
          }
          controller.add(
            RefreshProgress(total, current, success, failed, skipped),
          );
        }
      }();
      updateFutures.add(f);
    }

    await Future.wait(updateFutures);

    notifyListeners();
    controller.close();
  }
}

class RefreshProgress {
  final int total;
  final int current;
  final int success;
  final int failed;
  final int skipped;

  RefreshProgress(
    this.total,
    this.current,
    this.success,
    this.failed,
    this.skipped,
  );
}
