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

/// 一次「存储目录失效 → 自动回退」的记录。
///
/// 存储目录失效（SAF 授权被系统收回、用户删掉了自建目录、SD 卡卸载等）时 App
/// 会静默切回默认目录，界面上所有已下载的漫画随之消失，而文件其实还在原处。
/// 这里把原路径持久化下来，设置页据此提示用户「可以切回去」，而不是让用户以为
/// 数据丢了。
class LocalPathFallback {
  final String originalPath;

  final String fallbackPath;

  /// 失效原因，仅用于日志/排障：`not-writable` / `missing`。
  final String reason;

  final DateTime time;

  const LocalPathFallback({
    required this.originalPath,
    required this.fallbackPath,
    required this.reason,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
    'originalPath': originalPath,
    'fallbackPath': fallbackPath,
    'reason': reason,
    'time': time.millisecondsSinceEpoch,
  };

  static LocalPathFallback? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final originalPath = (raw['originalPath'] as String).trim();
      final fallbackPath = (raw['fallbackPath'] as String).trim();
      // 原路径为空的记录没有任何找回线索，直接视为无效残留丢弃，
      // 避免设置页永久挂着一张清不掉的「存储路径不可用」僵尸提示。
      if (originalPath.isEmpty || fallbackPath.isEmpty) return null;
      return LocalPathFallback(
        originalPath: originalPath,
        fallbackPath: fallbackPath,
        reason: (raw['reason'] as String?) ?? 'unknown',
        time: DateTime.fromMillisecondsSinceEpoch(raw['time'] as int),
      );
    } catch (_) {
      return null;
    }
  }
}

class LocalComic with HistoryMixin implements Comic {
  static List<String> _safeDecodeList(dynamic value) {
    try {
      return List.from(jsonDecode(value as String));
    } catch (_) {
      Log.error(
        "LocalComic",
        "Failed to decode list: ${value.toString().length > 200 ? value.toString().substring(0, 200) : value}",
      );
      return [];
    }
  }

  static ComicChapters? _safeDecodeChapters(dynamic value) {
    try {
      return ComicChapters.fromJsonOrNull(jsonDecode(value as String));
    } catch (_) {
      return null;
    }
  }

  @override
  final String id;

  @override
  final String title;

  @override
  final String subtitle;

  @override
  final List<String> tags;

  /// The name of the directory where the comic is stored
  final String directory;

  /// key: chapter id, value: chapter title
  ///
  /// chapter id is the name of the directory in `LocalManager.path/$directory`
  final ComicChapters? chapters;

  bool get hasChapters => chapters != null;

  /// relative path to the cover image
  @override
  final String cover;

  final ComicType comicType;

  final List<String> downloadedChapters;

  final DateTime createdAt;

  const LocalComic({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tags,
    required this.directory,
    required this.chapters,
    required this.cover,
    required this.comicType,
    required this.downloadedChapters,
    required this.createdAt,
  });

  LocalComic copyWith({
    String? id,
    String? title,
    String? subtitle,
    List<String>? tags,
    String? directory,
    ComicChapters? chapters,
    String? cover,
    ComicType? comicType,
    List<String>? downloadedChapters,
    DateTime? createdAt,
  }) => LocalComic(
    id: id ?? this.id,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    tags: tags ?? this.tags,
    directory: directory ?? this.directory,
    chapters: chapters ?? this.chapters,
    cover: cover ?? this.cover,
    comicType: comicType ?? this.comicType,
    downloadedChapters: downloadedChapters ?? this.downloadedChapters,
    createdAt: createdAt ?? this.createdAt,
  );

  LocalComic.fromRow(Row row)
    : id = row.columnAt(0) as String,
      title = row.columnAt(1) as String,
      subtitle = row.columnAt(2) as String,
      tags = _safeDecodeList(row.columnAt(3)),
      directory = row.columnAt(4) as String,
      chapters = _safeDecodeChapters(row.columnAt(5)),
      cover = row.columnAt(6) as String,
      comicType = ComicType(row.columnAt(7) as int),
      downloadedChapters = _safeDecodeList(row.columnAt(8)),
      createdAt = DateTime.fromMillisecondsSinceEpoch(row.columnAt(9) as int);

  File get coverFile => File(FilePath.join(baseDir, cover));

  String get baseDir => (directory.contains('/') || directory.contains('\\'))
      ? directory
      : FilePath.join(LocalManager().path, directory);

  /// 目录是否落在 SAF 树里（导入 / 下载到外部目录的漫画都会是这种，
  /// 形如 `android://primary:Comics/xxx` 或 `content://...`）。
  ///
  /// dart:io 的 [File] / [Directory] 打不开这类路径 —— `exists()` 直接
  /// 返回 false，`readAsBytes()` 抛 FileSystemException。封面裂图、本地
  /// 页显示「漫画不存在」都是踩在这里。
  bool get isSafDirectory =>
      directory.startsWith("android://") || directory.startsWith("content://");

  /// 封面的可读句柄：SAF 目录换成平台 File（[AndroidFile] 继承 [File]，
  /// 调用方不用区分），普通目录仍走 dart:io。
  File get coverFileHandle {
    final path = FilePath.join(baseDir, cover);
    if (isSafDirectory) {
      return AndroidFile.fromPathSync(path) ?? File(path);
    }
    return File(path);
  }

  /// 目录句柄，同上：SAF 目录换成 [AndroidDirectory]。
  Directory get directoryHandle {
    if (isSafDirectory) {
      return AndroidDirectory.fromPathSync(baseDir) ?? Directory(baseDir);
    }
    return Directory(baseDir);
  }

  @override
  String get description => "";

  @override
  String get sourceKey =>
      comicType == ComicType.local ? "local" : comicType.sourceKey;

  @override
  Map<String, dynamic> toJson() {
    return {
      "title": title,
      "cover": cover,
      "id": id,
      "subTitle": subtitle,
      "tags": tags,
      "description": description,
      "sourceKey": sourceKey,
      "chapters": chapters?.toJson(),
    };
  }

  @override
  int? get maxPage => null;

  void read({int? ep, int? group, int? page}) {
    var history = HistoryManager().find(id, comicType);
    int? firstDownloadedChapter;
    int? firstDownloadedChapterGroup;
    if (ep == null && downloadedChapters.isNotEmpty && chapters != null) {
      final chapters = this.chapters!;
      if (chapters.isGrouped) {
        // 需要跳出双层循环：只 break 内层会让后面任何一个含已下载章节的
        // 分组覆盖掉结果，最终定位到「最后一组」而不是第一组。
        outer:
        for (int i = 0; i < chapters.groupCount; i++) {
          var group = chapters.getGroupByIndex(i);
          var keys = group.keys.toList();
          for (int j = 0; j < keys.length; j++) {
            var chapterId = keys[j];
            if (downloadedChapters.contains(chapterId)) {
              firstDownloadedChapter = j + 1;
              firstDownloadedChapterGroup = i + 1;
              break outer;
            }
          }
        }
      } else {
        var keys = chapters.allChapters.keys;
        for (int i = 0; i < keys.length; i++) {
          if (downloadedChapters.contains(keys.elementAt(i))) {
            firstDownloadedChapter = i + 1;
            break;
          }
        }
      }
    }
    App.mainNavigatorKey?.currentContext?.to(
      () => Reader(
        type: comicType,
        cid: id,
        name: title,
        chapters: chapters,
        initialChapter: ep ?? history?.ep ?? firstDownloadedChapter,
        initialPage: ep != null ? (page ?? 1) : (page ?? history?.page),
        initialChapterGroup:
            group ?? history?.group ?? firstDownloadedChapterGroup,
        history: history ?? History.fromModel(model: this, ep: 0, page: 0),
        author: subtitle,
        tags: tags,
      ),
    );
  }

  @override
  HistoryType get historyType => comicType;

  @override
  String? get subTitle => subtitle;

  @override
  String? get language => null;

  @override
  String? get favoriteId => null;

  @override
  double? get stars => null;
}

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

  void _checkNoMedia() {
    if (!App.isAndroid) return;
    try {
      var dir = Directory(path);
      // 只在这个目录确实是给 App 用的（空的 / 刚建出来的）时才写 .nomedia。
      //
      // .nomedia 会让**整个目录树**里的图片、视频对系统相册隐藏，且用户很难察觉。
      // 之前不管目录里有什么都写：一旦用户把存储路径指向自己还在用的相册或共享
      // 文件夹，其中的媒体就整体从系统相册消失了。非空的目录一律不写。
      bool isEmpty;
      try {
        isEmpty = dir.listSync().isEmpty;
      } catch (_) {
        // 列不出来（权限/SAF 异常）时按非空处理，宁可不写也不误伤。
        isEmpty = false;
      }
      if (!isEmpty) return;
      var file = File(FilePath.join(path, '.nomedia'));
      if (!file.existsSync()) {
        file.createSync();
      }
    } catch (e, s) {
      // 防御：路径异常（如权限中途被收回）时不能让 init 直接崩掉。
      Log.error("IO", "Failed to write .nomedia: $e", s);
    }
  }

  /// Returns the number of conflicting files in [newPath] that already exist
  /// when copying from the current [directory]. Used to prompt the user with
  /// merge/overwrite/cancel choices before moving.
  Future<int> countConflicts(String newPath) async {
    final newDir = Directory(newPath);
    if (!newDir.existsSync()) return 0;
    // 只捕获字符串：Directory 对象（以及 this 上的 DB 句柄）不能跨 isolate。
    final targetRoot = newPath;
    final currentRoot = directory.path;
    try {
      // 必须 return：闭包里的赋值只改子 isolate 的副本，父 isolate 的变量
      // 不会变。之前这里 `count = walk(directory)` 导致恒返回 0，
      // 「合并/覆盖」确认框永不出现，接着按 overwrite=true 静默覆盖并清空源目录。
      return await Isolate.run(() {
        var n = 0;
        overrideIO(() {
          void walk(Directory src, String rel) {
            for (final entity in src.listSync(recursive: false)) {
              final name = p.basename(entity.path);
              final r = rel.isEmpty ? name : p.join(rel, name);
              if (entity is Directory) {
                walk(entity, r);
              } else if (entity is File) {
                if (File(p.join(currentRoot, r)).existsSync()) n++;
              }
            }
          }

          walk(Directory(targetRoot), '');
        });
        return n;
      });
    } catch (e, s) {
      Log.error("IO", "Failed to count conflicts: $e", s);
      return 0;
    }
  }

  // [overwrite] controls behaviour when [newPath] already contains files:
  //   true  -> copy all files from current [directory] to [newPath],
  //            overwriting collisions and then wipe the source.
  //   false -> only copy files that do not yet exist in [newPath] (merge),
  //            skip collisions, and then wipe the source.
  // Returns null on success, error message string on failure.
  Future<String?> setNewPath(String newPath, {bool overwrite = true}) async {
    if (_isMigrating) {
      return "A storage migration is already in progress".tl;
    }
    // Reject empty path. Some Android directory pickers return a non-null
    // entry whose `.path` is `""` when the user backs out without granting
    // permission; feeding that into `Directory('')` throws
    // `FileSystemException: Invalid directory., path = ''`.
    if (newPath.isEmpty) {
      return "Directory does not exist".tl;
    }
    // Reject SAF / content URIs: dart:io Directory cannot operate on URIs.
    if (newPath.startsWith('content://') || newPath.startsWith('file://')) {
      return "Please pick a regular file system directory, not a document tree"
          .tl;
    }
    // SAF 标识先折算，否则 Directory(...).exists() 恒为 false，会被误报成
    // 「目录不存在」；折算失败（SD 卡等）保持原样，行为与之前一致。
    newPath = await _asPlainPath(newPath);
    var newDir = Directory(newPath);
    bool exists;
    try {
      exists = await newDir.exists();
    } catch (e, s) {
      Log.error("IO", "Failed to stat new path: $e", s);
      return "Directory does not exist".tl;
    }
    if (!exists) {
      return "Directory does not exist".tl;
    }
    // 同一处目录可能有两种写法：当前存储路径是普通路径
    // （`/storage/emulated/0/Download/Comic`），而系统目录选择器交回来的是
    // SAF 树标识（`android://primary:Download/Comic`）。字符串不相等但物理上是
    // 同一个文件夹。若不识别这种「别名」，后续流程会把它当成「迁移到别处」：
    // 逐个文件「复制到自己身上」，然后把源目录清空 —— 整个书库被抹掉。
    final plainCurrent = await _plainPathOf(directory.path);
    final plainTarget = await _plainPathOf(newDir.path);
    if (p.equals(plainCurrent ?? directory.path, plainTarget ?? newDir.path)) {
      Log.warning(
        "Local",
        "Storage path '${newDir.path}' points to the current directory "
            "'${directory.path}'; skipping migration.",
      );
      return null;
    }
    // 当前目录是「上次失效后临时切过去的目录」时，里面没有属于用户的文件
    // （用户的文件还在 pendingPathFallback.originalPath 里）。这时走迁移流程
    // 只会复制一个空目录再把它删掉，还会对目标目录里已有的文件弹一次毫无意义
    // 的「冲突」对话框。改成纯切换（不搬运、不清空）。
    final pending = _pendingFallback;
    if (pending != null && p.equals(directory.path, pending.fallbackPath)) {
      bool empty;
      try {
        empty = directory.listSync().isEmpty;
      } catch (_) {
        // 列不出来就按非空处理：宁可走迁移，也不要漏搬用户的文件。
        empty = false;
      }
      if (empty) {
        return await switchPathWithoutMoving(newPath);
      }
    }
    // 迁移前必须让存储目录「静默」：流程是复制到新目录 → 删除旧目录 → 切换
    // 路径，若此时下载任务仍在往旧目录写文件，复制可能漏掉或只复制一半，
    // 随后旧目录被清空 → 这一话直接丢失。
    _isMigrating = true;
    notifyListeners();
    final paused = <DownloadTask>[];
    for (final task in downloadingTasks) {
      if (!task.isPaused) {
        task.pause();
        paused.add(task);
      }
    }
    // 被取消的图片下载可能正卡在 writeAsBytes 的 await 中无法中断，
    // 给一点时间让它落盘，避免复制过程中文件被改写/截断。
    await Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      return await _moveTo(newDir, overwrite: overwrite, paused: paused);
    } finally {
      _isMigrating = false;
      notifyListeners();
    }
  }

  /// Performs the actual copy -> wipe -> switch. Extracted from [setNewPath]
  /// so the paused download tasks can always be resumed (or redirected) no
  /// matter which step fails.
  Future<String?> _moveTo(
    Directory newDir, {
    required bool overwrite,
    required List<DownloadTask> paused,
  }) async {
    final oldRoot = directory.path;
    final oldDir = Directory(oldRoot);
    try {
      final copied = await _copyWithStrategy(
        directory,
        newDir,
        overwrite: overwrite,
      );
      // 下一步就是清空旧目录：必须先确认文件真的落到新目录了。
      await _verifyCopy(directory, newDir, copied);
    } catch (e, s) {
      Log.error("IO", "Failed to move comics: $e", s);
      // 复制失败：旧目录数据完好，恢复下载任务继续写旧目录。
      _resumePausedTasks(paused, null, oldRoot);
      return "Failed to move comics. Check storage permission and try again."
          .tl;
    }
    // 顺序很关键：先把新路径落盘、再清空旧目录。之前是反的，一旦写
    // local_path 失败（磁盘满/只读），旧目录已经被删空、path 却仍指向它，
    // 下次启动读到的就是空库，文件实际躺在无人知晓的新目录里。
    try {
      await File(
        FilePath.join(App.dataPath, 'local_path'),
      ).writeAsString(newDir.path);
    } catch (e, s) {
      Log.error("IO", "Failed to persist local_path: $e", s);
      _resumePausedTasks(paused, null, oldRoot);
      return "Failed to save storage path. Please try again.".tl;
    }
    path = newDir.path;
    try {
      await oldDir.deleteContents(recursive: true);
    } catch (e, s) {
      // 复制已成功且新路径已生效，旧目录清理失败不致命：残留可手动清理。
      Log.error("IO", "Failed to clean old directory: $e", s);
    }
    _checkNoMedia();
    // 迁移完成：只有搬过去的正是原目录时，「原目录还有文件」的提示才该撤掉，
    // 见 [_resolveFallbackFor]。
    await _resolveFallbackFor(newDir.path);
    // 成功迁移：把进行中的下载任务重定向到新目录，否则恢复后它们会继续写
    // 已被清空的旧目录，导致同一部漫画的文件分裂在两处。
    _resumePausedTasks(paused, newDir.path, oldRoot);
    return null;
  }

  void _resumePausedTasks(
    List<DownloadTask> tasks,
    String? newRoot,
    String oldRoot,
  ) {
    for (final task in tasks) {
      if (newRoot != null && task.path != null) {
        task.path = _remapRoot(task.path!, oldRoot, newRoot);
      }
      try {
        task.resume();
      } catch (e, s) {
        Log.error("IO", "Failed to resume download task: $e", s);
      }
    }
  }

  /// Rewrites [taskPath] so it points into [newRoot] instead of [oldRoot].
  String _remapRoot(String taskPath, String oldRoot, String newRoot) {
    if (p.equals(taskPath, oldRoot)) return newRoot;
    try {
      final rel = p.relative(taskPath, from: oldRoot);
      // 以 '..' 开头说明 taskPath 不在旧目录下（异常数据），保持原样。
      if (rel.startsWith('..')) return taskPath;
      return p.join(newRoot, rel);
    } catch (e) {
      // p.relative 在跨盘符等情况下会抛异常，保持原路径即可。
      Log.error("IO", "Failed to remap download path: $e", null);
      return taskPath;
    }
  }

  /// 纯 dart:io 的递归复制见 [copyDirectoryContentsSync]。
  ///
  /// 返回**实际写进目标**的文件数。调用方（迁移 / 收拢旧目录）必须拿它做校验：
  /// 兼容层在写不进去时曾静默跳过，只看「有没有抛异常」会把假迁移当成功，
  /// 紧接着清空源目录 → 数据真丢。
  Future<int> _copyWithStrategy(
    Directory source,
    Directory destination, {
    required bool overwrite,
  }) async {
    return await Isolate.run(() {
      var copied = 0;
      overrideIO(() {
        void walk(Directory src, Directory dst) {
          for (final entity in src.listSync(recursive: false)) {
            final name = p.basename(entity.path);
            final target = Directory(FilePath.join(dst.path, name));
            if (entity is File) {
              if (target.existsSync() && !overwrite) {
                continue;
              }
              try {
                if (target.existsSync()) target.deleteSync();
              } catch (e) {
                Log.warning("IO", "Failed to remove existing target ${target.path}: $e");
              }
              if (target.path.startsWith('content://') ||
                  target.path.startsWith('android://')) {
                // SAF destination: dart:io's File.copySync does not understand
                // SAF tree URIs and throws PathNotFoundException. Route the
                // copy through AndroidFile (which is backed by native
                // DocumentsContract) so the file is written into the tree.
                var safFile = AndroidFile.fromPathSync(target.path);
                safFile ??= (() {
                  // File does not exist yet. Ensure its parent directory
                  // exists in the SAF tree, then resolve the file again so
                  // writeAsBytesSync has a valid descriptor to write to.
                  final parent = AndroidDirectory.fromPathSync(
                    p.dirname(target.path),
                  );
                  parent?.createSync(recursive: true);
                  return AndroidFile.fromPathSync(target.path);
                })();
                if (safFile == null) {
                  // 绝不能静默跳过：调用方（迁移 / 收拢外部漫画）把「没抛异常」
                  // 当作复制成功，随后会清空旧目录 —— 文件就真没了。
                  throw FileSystemException(
                    "Cannot create file in the selected folder",
                    target.path,
                  );
                }
                safFile.writeAsBytesSync(entity.readAsBytesSync());
              } else {
                entity.copySync(target.path);
              }
              copied++;
            } else if (entity is Directory) {
              if (!target.existsSync()) {
                target.createSync(recursive: true);
              }
              walk(entity, target);
            }
          }
        }

        walk(source, destination);
      });
      return copied;
    });
  }

  /// [dir] 是否位于当前存储目录 [path] 之下。
  ///
  /// 用规范化后的前缀比较而不是 `contains`：后者会把 `/data/ComicBackup`
  /// 误判成在 `/data/Comic` 之下。SAF 路径（`android://...`）分隔符同样是 `/`，
  /// 因此这里同时接受平台分隔符和 `/`。
  bool _isUnderStorageRoot(String dir) {
    if (dir.isEmpty) return true;
    var root = p.normalize(path);
    var target = p.normalize(dir);
    if (p.equals(root, target)) return true;
    for (var sep in [p.separator, '/']) {
      if (sep.isEmpty) continue;
      if (target.startsWith('$root$sep')) return true;
    }
    return false;
  }

  /// 文件不在当前存储目录下的本地漫画。
  ///
  /// 导入本地漫画时 `directory` 可能被写成绝对路径（见 import_comic.dart），
  /// 这些漫画的文件散落在 [path] 之外 —— 正是「Move to Current Storage Path」
  /// 要归拢的对象。因此判据必须是每部漫画的 baseDir，而不是拿存储根目录和它
  /// 自己相比（那样恒等，功能永远是死的）。
  List<LocalComic> get externalComics {
    var result = <LocalComic>[];
    var res = _db.select('SELECT * FROM comics;');
    for (var row in res) {
      LocalComic comic;
      try {
        comic = LocalComic.fromRow(row);
      } catch (e) {
        // 单行损坏不该让整个设置页的功能失效。
        Log.error("Local", "Failed to read a local comic row: $e", null);
        continue;
      }
      if (!_isUnderStorageRoot(comic.baseDir)) {
        result.add(comic);
      }
    }
    return result;
  }

  /// 在 [root] 下挑一个不冲突的目录名。
  String _uniqueDirName(String root, String name, Set<String> used) {
    var base = name.trim();
    if (base.isEmpty) base = 'comic';
    if (!used.contains(base)) return base;
    for (var i = 1; i < 10000; i++) {
      var candidate = '${base}_$i';
      if (!used.contains(candidate)) return candidate;
    }
    return '${base}_${DateTime.now().millisecondsSinceEpoch}';
  }

  /// 把 [externalComics] 的文件夹搬进当前存储目录，并把数据库里的 `directory`
  /// 改写为相对目录名（之后 baseDir 就会解析到新位置）。
  ///
  /// 与 [setNewPath] 的区别：[setNewPath] 是「整个存储目录搬家」，这里是
  /// 「把散落的单部漫画收进来」，存储路径设置本身不变。
  /// 返回 null 表示成功，否则返回错误信息。
  Future<String?> gatherExternalComics() async {
    if (_isMigrating) {
      return "A storage migration is already in progress".tl;
    }
    var comics = externalComics;
    if (comics.isEmpty) return null;
    var root = path;
    _isMigrating = true;
    notifyListeners();
    var paused = <DownloadTask>[];
    for (var task in downloadingTasks) {
      if (!task.isPaused) {
        task.pause();
        paused.add(task);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    var moved = 0;
    var failed = 0;
    try {
      var rootDir = Directory(root);
      if (!await rootDir.exists()) {
        await rootDir.create(recursive: true);
      }
      var used = <String>{};
      try {
        for (var entity in rootDir.listSync(recursive: false)) {
          used.add(p.basename(entity.path));
        }
      } catch (e) {
        Log.warning("IO", "Failed to list target root $root: $e");
      }
      for (var comic in comics) {
        var source = Directory(comic.baseDir);
        bool exists;
        try {
          exists = await source.exists();
        } catch (_) {
          exists = false;
        }
        if (!exists) {
          // 源目录已被外部删除，没什么可搬的，跳过而不是报错中断整批。
          failed++;
          continue;
        }
        var name = _uniqueDirName(root, p.basename(comic.baseDir), used);
        used.add(name);
        var destination = Directory(FilePath.join(root, name));
        try {
          final copied = await _copyWithStrategy(
            source,
            destination,
            overwrite: false,
          );
          // 紧接着就删源目录：先复核文件真的搬过去了。
          await _verifyCopy(source, destination, copied);
          // 只有复制成功才删源，避免两头都不完整。
          await source.delete(recursive: true);
        } catch (e, s) {
          Log.error("IO", "Failed to move comic '${comic.title}': $e", s);
          // 清掉可能残留的半成品，防止下次导入出现半套文件。
          try {
            if (await destination.exists()) {
              await destination.delete(recursive: true);
            }
          } catch (e) {
            Log.warning("IO", "Failed to clean up partial move ${destination.path}: $e");
          }
          failed++;
          continue;
        }
        _db.execute(
          'UPDATE comics SET directory = ? WHERE id = ? AND comic_type = ?;',
          [name, comic.id, comic.comicType.value],
        );
        moved++;
      }
      notifyListeners();
      if (moved == 0) {
        return "Failed to move comics. Check storage permission and try again."
            .tl;
      }
      if (failed > 0) {
        Log.warning(
          "Local",
          "Moved $moved comic(s) into storage path, $failed failed.",
        );
      }
      return null;
    } finally {
      _isMigrating = false;
      // 存储根目录没变，下载任务原地恢复即可。
      _resumePausedTasks(paused, null, root);
      notifyListeners();
    }
  }

  /// 探测公共 Download/Comic 目录是否可用（Android）。
  /// 用 getExternalStorageDirectory() 拿当前用户的外部存储根，避免硬编码
  /// /storage/emulated/0 在多用户 / 应用分身场景下写错目录。可用返回完整路径，
  /// 不可用（未授予"所有文件访问"等）返回 null，由调用方自行回退。
  Future<String?> detectDownloadComicPath() async {
    if (!App.isAndroid) return null;
    // 必须是真正的公共 Download 目录（/storage/emulated/0/Download/Comic）。
    // 注意 path_provider 的 getExternalStorageDirectory() 返回的是 **app 专属**
    // 目录（/storage/emulated/0/Android/data/<pkg>/files），用它拼出来的
    // "Download/Comic" 仍然藏在私有目录里：文件管理器里根本不是用户认知的
    // Download，卸载 app 还会被一起删掉。
    var root = await publicStorageRoot();
    root ??= (await getExternalStorageDirectory())?.path;
    if (root == null) return null;
    try {
      var comicDir = Directory(FilePath.join(root, 'Download', 'Comic'));
      if (!comicDir.existsSync()) {
        comicDir.createSync(recursive: true);
      }
      var probe = File(FilePath.join(comicDir.path, 'kongcomic_probe'));
      probe.createSync();
      probe.deleteSync();
      return comicDir.path;
    } catch (e) {
      Log.warning("IO", "Cannot use Download/Comic: $e");
      return null;
    }
  }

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

  Future<String> findDefaultPath() async {
    if (App.isAndroid) {
      // 公共 Download/Comic 需要「所有文件访问」权限。先查状态再决定：没授予还硬
      // 去探测，结果必然是写测试文件失败后静默回退 —— 用户以为默认在
      // Download/Comic，实际不在。设置页提供了授权入口，授予后这里会自动生效。
      if (await hasAllFilesAccess()) {
        var comic = await detectDownloadComicPath();
        if (comic != null) {
          return comic;
        }
      }
      var external = await getExternalStorageDirectories();
      if (external != null && external.isNotEmpty) {
        return FilePath.join(external.first.path, 'local');
      } else {
        return FilePath.join(App.dataPath, 'local');
      }
    } else if (App.isIOS) {
      var oldPath = FilePath.join(App.dataPath, 'local');
      if (Directory(oldPath).existsSync() &&
          Directory(oldPath).listSync().isNotEmpty) {
        return oldPath;
      } else {
        var directory = await getApplicationDocumentsDirectory();
        return FilePath.join(directory.path, 'local');
      }
    } else {
      return FilePath.join(App.dataPath, 'local');
    }
  }

  /// 目录是否真的可写：能创建且能删除一个测试文件才算数。
  ///
  /// 只 [exists] 是不够的 —— SAF 授权被收回的目录仍然"存在"，但一写就抛异常。
  Future<bool> canWrite(String dir) async {
    try {
      var directory = Directory(dir);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      var testFile = File(FilePath.join(dir, 'kongcomic_test'));
      testFile.createSync();
      testFile.deleteSync();
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 切回默认目录，并记下这次失效（供设置页提示找回）。
  ///
  /// 之前这里是静默 `path = await findDefaultPath()`：文件还在原目录，界面却
  /// 什么都不剩，用户只会以为数据被 App 弄丢了。现在至少留一条可追踪的记录。
  Future<void> _fallbackToDefaultPath(
    String previousPath,
    String reason,
  ) async {
    var fallback = await findDefaultPath();
    if (!await canWrite(fallback)) {
      // 兜底中的兜底：App 私有目录几乎不可能写不进去。
      fallback = FilePath.join(App.dataPath, 'local');
      try {
        Directory(fallback).createSync(recursive: true);
      } catch (e) {
        Log.warning("IO", "Failed to create fallback dir $fallback: $e");
      }
    }
    if (p.equals(previousPath, fallback)) {
      // 默认目录就是当前目录，切换毫无意义，也不必打扰用户。
      path = fallback;
      return;
    }
    var record = LocalPathFallback(
      originalPath: previousPath,
      fallbackPath: fallback,
      reason: reason,
      time: DateTime.now(),
    );
    _pendingFallback = record;
    try {
      File(
        FilePath.join(App.dataPath, _pathFallbackFile),
      ).writeAsString(jsonEncode(record.toJson()));
    } catch (e, s) {
      Log.error("IO", "Failed to persist invalid path flag: $e", s);
    }
    Log.warning(
      "Local",
      "Storage path is unavailable ($reason): '$previousPath'. "
          "Falling back to '$fallback'. Files are still in the original folder.",
    );
    path = fallback;
  }

  Future<void> _loadPathFallback() async {
    try {
      var file = File(FilePath.join(App.dataPath, _pathFallbackFile));
      if (!file.existsSync()) {
        _pendingFallback = null;
        return;
      }
      _pendingFallback = LocalPathFallback.fromJson(
        jsonDecode(file.readAsStringSync()),
      );
      if (_pendingFallback == null) {
        // 内容损坏：宁可不提示，也不要拿半截路径去误导用户。
        file.deleteIgnoreError();
      }
    } catch (e, s) {
      Log.error("IO", "Failed to read invalid path flag: $e", s);
      _pendingFallback = null;
    }
  }

  /// 用户选择「忽略」：接受当前（临时）目录，并且不再提示。
  ///
  /// 必须把当前目录写进 `local_path`。否则下次启动读到的还是那个失效的原目录，
  /// 探测失败后又重新弹提示 —— 「忽略」形同虚设。
  Future<void> acceptCurrentPath() async {
    try {
      await File(FilePath.join(App.dataPath, 'local_path')).writeAsString(path);
    } catch (e, s) {
      Log.error("IO", "Failed to persist local_path: $e", s);
    }
    await clearPathFallback();
  }

  /// 用户已处理（切回原目录 / 另选目录 / 主动忽略），丢弃提示。
  Future<void> clearPathFallback() async {
    _pendingFallback = null;
    try {
      File(FilePath.join(App.dataPath, _pathFallbackFile)).deleteIgnoreError();
    } catch (e) {
      Log.warning("IO", "Failed to delete path fallback marker: $e");
    }
    notifyListeners();
  }

  /// 目录是否存在（不创建），异常一律按「不存在」处理。
  Future<bool> _exists(String dir) async {
    try {
      return await Directory(dir).exists();
    } catch (_) {
      return false;
    }
  }

  /// 存储目录是否存在，带一次短暂重试。
  ///
  /// 与 [_probeWritable] 同理：开机后立刻被拉起时，外部存储可能还没挂载完，
  /// 一次 `exists()` 返回 false 不代表用户把目录删了。
  Future<bool> _directoryExistsWithRetry() async {
    bool exists() {
      try {
        return directory.existsSync();
      } catch (_) {
        return false;
      }
    }

    if (exists()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return exists();
  }

  /// [canWrite] 带一次短暂重试。
  ///
  /// 冷启动时外部存储（尤其 SAF 授权树所在的卷）可能还没挂载完，一次探测失败
  /// 就判定目录失效过于激进 —— 随后 App 会切到临时目录并弹「存储路径不可用」，
  /// 而用户什么都没做错。
  Future<bool> _probeWritable(String dir) async {
    if (await canWrite(dir)) return true;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return canWrite(dir);
  }

  /// 上次判定失效的原目录如果重新可用了，静默恢复并清掉提示。
  ///
  /// `local_path` 现在保存的是用户真正选定的目录（回退只作用于内存），所以
  /// 权限补回来 / 存储重新挂载之后，这一次启动就能把漫画找回来，不需要用户
  /// 再去设置页点「使用原文件夹」。
  Future<bool> _restoreOriginalPathIfUsable() async {
    final pending = _pendingFallback;
    if (pending == null) return false;
    if (pending.originalPath.isEmpty) return false;
    // 原目录可能是 SAF 标识：不折算的话 _exists / canWrite 都拿不到真实目录，
    // 「权限补回来后自动恢复」这条路就永远走不通。
    final original = await _asPlainPath(pending.originalPath);
    if (p.equals(original, path)) {
      // 当前目录就是用户当初选定的那个，只是写法不同（SAF 标识 vs 普通路径）。
      // 文件从来没离开过，这条「原目录里还有文件」的提示属于误报：目录确实
      // 可写就直接清掉，否则每次启动都会再挂出来。
      if (await _probeWritable(path)) {
        await clearPathFallback();
        return true;
      }
      return false;
    }
    // 必须先确认目录真的还在：canWrite 内部会 create(recursive: true)，对着一个
    // 已经被删掉的路径也能「成功」，那会把恢复变成一个空目录，问题反而被藏起来。
    final stillThere = await _exists(original);
    if (!stillThere) return false;
    if (!await _probeWritable(original)) return false;
    path = original;
    await clearPathFallback();
    Log.warning("Local", "Storage path recovered: '$original'");
    return true;
  }

  Future<void> _checkPathValidation() async {
    var previous = path;
    if (await _probeWritable(path)) {
      // 注意：这里**不**清除失效提示。它与「当前 path 是否可用」是两件事：
      // 提示说的是「原目录里的文件还在」，由 [_restoreOriginalPathIfUsable]
      // 或用户主动操作来收尾。
      return;
    }
    await _fallbackToDefaultPath(previous, 'not-writable');
  }

  /// 把 `android://primary:<rel>` 形式的 SAF 路径折算成等价的普通路径。
  ///
  /// 非 SAF 路径、非 `primary:` 卷（例如 SD 卡 `1A2B-3C4D:`）或拿不到公共存储
  /// 根时返回 null，调用方自行退回原字符串。
  Future<String?> _plainPathOf(String path) async {
    const prefix = 'android://';
    const primary = 'primary:';
    if (!path.startsWith(prefix)) return null;
    final id = path.substring(prefix.length);
    if (!id.startsWith(primary)) return null;
    final root = await publicStorageRoot();
    if (root == null) return null;
    final rel = id.substring(primary.length);
    return rel.isEmpty ? root : p.join(root, rel);
  }

  /// 把 SAF 树标识折算成普通文件系统路径，普通路径原样返回。
  ///
  /// `local_path` 里可能存的是系统目录选择器交回来的 `android://primary:...`，
  /// 而 [path] / [directory] 会被直接喂给 dart:io 的 Directory/File。dart:io 不
  /// 认识 `android://`，`existsSync()` 恒为 false，于是每次启动都被判成「目录已
  /// 删除」，红卡片「存储路径不可用」永远消不掉，「使用原文件夹」也会跟着报
  /// 「目录不存在」—— 目录其实一直都在。
  ///
  /// 折算失败（非 primary 卷，例如 SD 卡）时保留原字符串，行为与之前一致。
  Future<String> _asPlainPath(String raw) async {
    if (!raw.startsWith('android://')) return raw;
    return await _plainPathOf(raw) ?? raw;
  }

  /// 只把存储目录切换到 [newPath]，**不搬运任何文件**。
  ///
  /// 用于「目录失效后找回原目录」：文件本来就在 [newPath] 里。若走
  /// [setNewPath]，它会把当前（空的临时）目录复制过去并清空目标 ——
  /// 恰好把用户的数据抹掉，所以这里必须是纯切换。
  /// 返回 null 表示成功，否则返回错误信息。
  Future<String?> switchPathWithoutMoving(String newPath) async {
    if (newPath.isEmpty) {
      return "Directory does not exist".tl;
    }
    if (newPath.startsWith('content://') || newPath.startsWith('file://')) {
      return "Please pick a regular file system directory, not a document tree"
          .tl;
    }
    // SAF 标识先折算：不折算的话下面的 exists / canWrite 都拿不到真实目录，
    // 「使用原文件夹」会永远返回「目录不存在」，红卡片因此消不掉。
    newPath = await _asPlainPath(newPath);
    var dir = Directory(newPath);
    bool exists;
    try {
      exists = await dir.exists();
    } catch (e, s) {
      Log.error("IO", "Failed to stat path: $e", s);
      return "Directory does not exist".tl;
    }
    if (!exists) {
      return "Directory does not exist".tl;
    }
    if (!await canWrite(newPath)) {
      return "Cannot write to this directory".tl;
    }
    try {
      await File(
        FilePath.join(App.dataPath, 'local_path'),
      ).writeAsString(newPath);
    } catch (e, s) {
      Log.error("IO", "Failed to persist local_path: $e", s);
      return "Failed to save storage path. Please try again.".tl;
    }
    path = newPath;
    // 这里刻意不写 .nomedia：目录由用户选定且可能还在被其它应用使用，
    // 写进去会让其中的图片/视频对系统相册整体隐藏。
    // 提示只在切回的正是原目录时才撤，见 [_resolveFallbackFor]。
    await _resolveFallbackFor(newPath);
    notifyListeners();
    return null;
  }

  /// 把「上次失效的原目录」里的文件搬进**当前**存储目录，然后清掉提示。
  ///
  /// 设置页提示条里那张红卡片说的是「路径改了，旧文件没跟过来」——过去只给了
  /// 「切回原目录 / 另选目录」两条路，想「留在新路径并把旧文件搬来」只能先切回、
  /// 再重新选一次目录，绕两圈还要求用户记住旧路径。这个方法把那条路补上：
  /// 直接把旧目录内容复制进当前目录，**不再切换路径**（已经在新路径上了）。
  ///
  /// 顺序刻意是「先复制、复制成功了才清空源目录」：中途失败时旧数据仍完整，
  /// 用户可以重试，不会两头空。清理失败不致命（残留可手动删），与 [setNewPath]
  /// 的 [_moveTo] 同策略。返回 null 表示成功，否则返回错误信息。
  Future<String?> adoptOriginalFiles({bool overwrite = false}) async {
    final pending = _pendingFallback;
    if (pending == null) return null;
    if (_isMigrating) return "A storage migration is already in progress".tl;
    // 空路径必须先挡掉：`Directory('')` 会解析成进程当前工作目录，
    // 后面的复制会去搬一个毫不相干的目录（记录损坏时 originalPath 可能是空串）。
    if (pending.originalPath.trim().isEmpty) {
      return "Directory does not exist".tl;
    }
    final source = Directory(pending.originalPath);
    bool exists;
    try {
      exists = await source.exists();
    } catch (_) {
      exists = false;
    }
    if (!exists) {
      return "Directory does not exist".tl;
    }
    if (await isSameAsCurrentPath(pending.originalPath)) {
      // 当前路径已经就是那个原目录（两种写法都算）：没有可搬的东西。
      await clearPathFallback();
      return null;
    }
    // 与 [setNewPath] 同理：复制期间下载任务必须停手，否则会边写边拷，
    // 复制出来的可能只是半话文件。
    _isMigrating = true;
    notifyListeners();
    final paused = <DownloadTask>[];
    for (final task in downloadingTasks) {
      if (!task.isPaused) {
        task.pause();
        paused.add(task);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final target = path;
    // 目标若是 SAF 树（`android://primary:...`），先折算成等价的普通路径再复制。
    // SAF 逐文件写要经过 DocumentsContract 解析父子关系，目录刚建出来的那几秒
    // 子文件常解析不到 —— 实测会出现「目录建好了、文件一个都没进去」却一路
    // 返回成功的假迁移。有普通路径就走普通 IO：写不进去会抛异常，而不是静默
    // 跳过；折算不出来（真 SAF 树 / 非 primary 卷）才退回原路径。
    //
    // 这里刻意用 `plainDir == null` 判断而不是 `identical(destination, directory)`：
    // `directory` 是个 getter（每次访问都 new 一个 Directory），两次取值永远不
    // identical，那样写会把 SAF 目标误判成普通路径 —— 拿 `android://...` 去
    // mkdir 会在进程当前目录下建一个同名文件夹，复制「成功」后清空源目录，
    // 文件就真丢了。
    Directory? plainDir;
    final plainTarget = await _plainPathOf(directory.path);
    if (plainTarget != null && plainTarget.isNotEmpty) {
      final candidate = Directory(plainTarget);
      try {
        if (!await candidate.exists()) {
          await candidate.create(recursive: true);
        }
        plainDir = candidate;
      } catch (e, s) {
        Log.error("IO", "Failed to prepare target '$plainTarget': $e", s);
      }
    }
    var destination = plainDir ?? directory;
    try {
      final int copied;
      if (plainDir == null) {
        // 目标只在 SAF 树里（折算不出普通路径）：只能走兼容层。
        copied = await _copyWithStrategy(
          source,
          destination,
          overwrite: overwrite,
        );
      } else {
        // 两边都是普通路径 —— 纯 dart:io 复制，写不进去会抛异常而不是静默跳过。
        copied = copyDirectoryContentsSync(
          source.path,
          plainDir.path,
          overwrite: overwrite,
        );
      }
      // 「没抛异常」不等于搬成功：兼容层写不进去时会静默跳过，所以必须复核
      // 目标里到底有没有这些文件，否则紧接着清空源目录就是数据丢失。
      await _verifyCopy(source, destination, copied);
      Log.warning(
        "Local",
        "Adopted $copied file(s) from '${source.path}' to '${destination.path}'",
      );
    } catch (e, s) {
      Log.error(
        "IO",
        "Failed to adopt files from '${pending.originalPath}': $e",
        s,
      );
      _resumePausedTasks(paused, null, target);
      return "Failed to move comics. Check storage permission and try again."
          .tl;
    } finally {
      _isMigrating = false;
      notifyListeners();
    }
    try {
      await source.deleteContents(recursive: true);
    } catch (e, s) {
      // 复制已落盘，旧目录清理失败不影响使用。
      Log.error("IO", "Failed to clean old directory: $e", s);
    }
    // 搬完了，提示没有意义：写 local_path 并清掉 pending 记录。
    await acceptCurrentPath();
    _resumePausedTasks(paused, null, target);
    return null;
  }

  /// [other] 是否就是当前存储目录。
  ///
  /// 同一个目录可能有两种写法（普通路径 / SAF 的 `android://primary:`），
  /// 字符串比较会漏判，这里统一折算后再比。
  Future<bool> isSameAsCurrentPath(String other) async {
    final a = await _plainPathOf(directory.path) ?? directory.path;
    final b = await _plainPathOf(other) ?? other;
    return p.equals(a, b);
  }

  /// [path] 是否是普通文件系统路径（非 SAF 树 URI）。
  bool _isPlainPath(String path) =>
      !path.startsWith('android://') &&
      !path.startsWith('content://') &&
      !path.startsWith('file://');

  /// 复制后复核：确认 [source] 里的文件在 [destination] 里都有一份。
  ///
  /// 这是「复制成功才能清空源目录」这条约定的最后一道闸门。[copied] 只说明
  /// **这次写了几个**——目标已有同名文件时会被刻意跳过（不覆盖用户新下载的
  /// 内容），跳过并不等于失败，所以不能拿它和源文件数简单相减。
  ///
  /// - 两边都是普通路径：按相对路径逐个核对，缺一个就抛异常。
  /// - 目标在 SAF 树里（无法可靠 list）：退回粗校验 —— 源里有文件、一个都没
  ///   写进去，就判失败。宁可让用户重试，也不能清掉唯一一份数据。
  Future<void> _verifyCopy(
    Directory source,
    Directory destination,
    int copied,
  ) async {
    String src;
    String dst;
    try {
      src = await _plainPathOf(source.path) ?? source.path;
      dst = await _plainPathOf(destination.path) ?? destination.path;
    } catch (e, s) {
      Log.error("IO", "Failed to resolve copy paths: $e", s);
      src = source.path;
      dst = destination.path;
    }
    if (_isPlainPath(src) && _isPlainPath(dst)) {
      final missing = findMissingFiles(src, dst);
      if (missing.isNotEmpty) {
        throw FileSystemException(
          "Cannot write ${missing.length} file(s) into the selected folder",
          missing.first,
        );
      }
      return;
    }
    if (copied == 0 && _isPlainPath(src)) {
      int expected;
      try {
        expected = countFilesSync(src);
      } catch (_) {
        return;
      }
      if (expected > 0) {
        throw FileSystemException(
          "Nothing was copied into the selected folder",
          src,
        );
      }
    }
  }

  /// 切换目录后决定要不要撤掉「原目录失效」提示。
  ///
  /// 提示说的是「你原来的文件还在 originalPath 里」。只有新的存储目录就是
  /// 那个原目录（同一种目录的两种写法都算）时，文件才算真的找回来了，提示才
  /// 该清除。切到别的目录时文件并没有跟过来，清掉提示等于抹掉用户唯一一条
  /// 找回线索 —— 那时提示继续挂着，用户仍可「忽略」或再切一次。
  Future<void> _resolveFallbackFor(String newPath) async {
    final pending = _pendingFallback;
    if (pending == null) return;
    final plainNew = await _plainPathOf(newPath);
    final plainOriginal = await _plainPathOf(pending.originalPath);
    if (p.equals(plainNew ?? newPath, plainOriginal ?? pending.originalPath)) {
      await clearPathFallback();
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
    notifyListeners();
  }

  void remove(String id, ComicType comicType) {
    _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
      id,
      comicType.value,
    ]);
    notifyListeners();
  }

  void removeComic(LocalComic comic) {
    remove(comic.id, comic.comicType);
    notifyListeners();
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

  Future<List<String>> getImages(String id, ComicType type, Object ep) async {
    if (ep is! String && ep is! int) {
      throw "Invalid page".tl;
    }
    var comic = find(id, type) ?? (throw "Local comic not found".tl);
    var directory = Directory(comic.baseDir);
    if (comic.hasChapters) {
      var cid = ep is int
          ? comic.chapters!.ids.elementAtOrNull(ep - 1)
          : (ep as String);
      if (cid == null) {
        throw "Chapter not found".tl;
      }
      cid = getChapterDirectoryName(cid);
      directory = Directory(FilePath.join(directory.path, cid));
    }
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

  bool isDownloading(String id, ComicType type) {
    return downloadingTasks.any(
      (element) => element.id == id && element.comicType == type,
    );
  }

  Future<Directory> findValidDirectory(
    String id,
    ComicType type,
    String name,
  ) async {
    var comic = find(id, type);
    if (comic != null) {
      return Directory(FilePath.join(path, comic.directory));
    }
    const comicDirectoryMaxLength = 80;
    if (name.length > comicDirectoryMaxLength) {
      name = name.substring(0, comicDirectoryMaxLength);
    }
    var dir = findValidDirectoryName(path, name);
    return Directory(FilePath.join(path, dir)).create().then((value) => value);
  }

  /// True right after [completeTask] ran, cleared by [removeTask].
  ///
  /// Lets the download notification tell "the queue finished" apart from
  /// "the user cancelled", since both end with an empty queue.
  bool lastTaskCompleted = false;

  /// Resume the head of the queue.
  ///
  /// A task that failed keeps `isError == true` and stays at the head.
  /// Resuming it blindly would retry it forever and starve every task added
  /// after it — the queue would look alive while nothing progresses. So push
  /// a failed head task to the tail (the user can still retry it manually)
  /// before starting the next one.
  void _resumeHead() {
    if (_isMigrating) return;
    if (downloadingTasks.isEmpty) return;
    if (downloadingTasks.first.isError && downloadingTasks.length > 1) {
      final failed = downloadingTasks.removeAt(0);
      downloadingTasks.add(failed);
      notifyListeners();
      saveCurrentDownloadingTasks();
    }
    // Only auto-start the head when the user did not pause it and it is not in
    // an error state. `isPaused` is intentionally *not* used here: it is
    // `!_isRunning`, so a freshly queued task reports `paused` and would never
    // start. `pausedByUser` records an explicit user pause instead.
    final head = downloadingTasks.firstOrNull;
    if (head != null && !head.pausedByUser && !head.isError) {
      head.resume();
    }
  }

  void completeTask(DownloadTask task) {
    add(task.toLocalComic());
    downloadingTasks.remove(task);
    lastTaskCompleted = true;
    notifyListeners();
    saveCurrentDownloadingTasks();
    // 迁移期间不允许自动放行下一个任务（否则它会往正在被清空的旧目录写）。
    _resumeHead();
  }

  void removeTask(DownloadTask task) {
    downloadingTasks.remove(task);
    lastTaskCompleted = false;
    notifyListeners();
    saveCurrentDownloadingTasks();
  }

  void moveToFirst(DownloadTask task) {
    // 空队列（任务刚完成/被取消）时 `.first` 抛 StateError；任务已不在队列里
    // 时 remove 空转 + insert 会把它「复活」并重新持久化。
    if (downloadingTasks.isEmpty || !downloadingTasks.contains(task)) return;
    if (identical(downloadingTasks.first, task)) return;
    var shouldResume = !downloadingTasks.first.isPaused;
    downloadingTasks.first.pause();
    downloadingTasks.remove(task);
    downloadingTasks.insert(0, task);
    notifyListeners();
    saveCurrentDownloadingTasks();
    if (shouldResume && !_isMigrating) {
      // The task was explicitly moved to the front, so start it even if it
      // previously failed.
      downloadingTasks.first.resume();
    }
  }

  Future<void> saveCurrentDownloadingTasks() async {
    // Implement mutex lock to prevent concurrent writes
    while (_saveTasksLock != null) {
      await _saveTasksLock!.future;
    }
    _saveTasksLock = Completer();

    try {
      var tasks = downloadingTasks.map((e) => e.toJson()).toList();
      await File(
        FilePath.join(App.dataPath, 'downloading_tasks.json'),
      ).writeAsString(jsonEncode(tasks));
    } finally {
      _saveTasksLock!.complete();
      _saveTasksLock = null;
    }
  }

  void restoreDownloadingTasks() {
    var file = File(FilePath.join(App.dataPath, 'downloading_tasks.json'));
    if (!file.existsSync()) return;
    List<dynamic> entries;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! List) {
        // 结构不对（被同步覆盖成 Map / 半截写入）：保留文件便于排查，
        // 不要一声不响地删掉整个队列。
        Log.error("LocalManager", "Unexpected downloading tasks format");
        return;
      }
      entries = decoded;
    } catch (e, s) {
      Log.error("LocalManager", "Failed to read downloading tasks: $e", s);
      return;
    }
    // 逐条容错：以前任意一条脏数据就会让整个 for 抛异常，外层 catch 直接
    // file.delete() —— 所有排队任务一起消失，用户无法恢复。
    for (final e in entries) {
      if (e is! Map) continue;
      try {
        final task = DownloadTask.fromJson(Map<String, dynamic>.from(e));
        if (task != null) downloadingTasks.add(task);
      } catch (err, s) {
        Log.error("LocalManager", "Skip broken downloading task: $err", s);
      }
    }
    // 崩溃/休眠恢复后自动续传：把队列从队头逐个放行（尊重 pausedByUser
    // 与 isError 规则）。之前这里只 restore 不 resume，导致重启后所有
    // 下载卡在「已暂停」，必须手动点恢复——这正是拷贝漫画式「休眠恢复
    // 自动续传」要补的体验缺口。
    kickDownloadQueue();
  }

  /// 唤醒下载队列：从队头开始自动续传，遵守 [_DownloadTask.pausedByUser] 与
  /// [DownloadTask.isError] 规则（见 [_resumeHead]）。
  ///
  /// 崩溃恢复与设备从休眠/后台唤醒时各调用一次即可。
  /// [ImagesDownloadTask.resume] 自带 `_isRunning` 守卫，对正在跑的任务重复
  /// 调用不会产生副作用。
  void kickDownloadQueue() => _resumeHead();

  /// Get all comics in a category
  List<LocalComic> getComicsByCategory(String category, LocalSortType sort) {
    var allComics = getComics(sort);
    var categories = appdata.settings['comicCategories'] as Map? ?? {};
    var comicIds = (categories[category] as List? ?? [])
        .map((e) => e.toString())
        .toSet();
    return allComics.where((c) => comicIds.contains(c.id)).toList();
  }

  /// Add a comic to a category
  void addToCategory(String comicId, String category) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    var list = List<String>.from(categories[category] as List? ?? []);
    if (!list.contains(comicId)) {
      list.add(comicId);
    }
    categories[category] = list;
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    notifyListeners();
  }

  /// Remove a comic from a category
  void removeFromCategory(String comicId, String category) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    var list = List<String>.from(categories[category] as List? ?? []);
    list.remove(comicId);
    if (list.isEmpty) {
      categories.remove(category);
    } else {
      categories[category] = list;
    }
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    notifyListeners();
  }

  /// Get all category names
  List<String> getCategories() {
    var categories = appdata.settings['comicCategories'] as Map? ?? {};
    return categories.keys.cast<String>().toList();
  }

  /// Rename a category
  void renameCategory(String oldName, String newName) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    categories[newName] = categories[oldName];
    categories.remove(oldName);
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    notifyListeners();
  }

  /// Delete a category
  void deleteCategory(String name) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    categories.remove(name);
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    notifyListeners();
  }

  /// Get categories for a specific comic
  List<String> getComicCategories(String comicId) {
    var categories = appdata.settings['comicCategories'] as Map? ?? {};
    var result = <String>[];
    for (var entry in categories.entries) {
      if ((entry.value as List).contains(comicId)) {
        result.add(entry.key);
      }
    }
    return result;
  }

  void addTask(DownloadTask task) {
    downloadingTasks.add(task);
    notifyListeners();
    saveCurrentDownloadingTasks();
    // 迁移期间新任务保持暂停，等迁移结束后由 _resumePausedTasks 统一放行。
    _resumeHead();
  }

  void deleteComic(LocalComic c, [bool removeFileOnDisk = true]) {
    if (removeFileOnDisk) {
      // 用 baseDir 而不是 join(path, directory)：导入外部漫画时 directory
      // 存的是绝对路径，join 会拼出一个不存在的嵌套路径，文件永远删不掉。
      var dir = Directory(c.baseDir);
      dir.deleteIgnoreError(recursive: true);
    }
    // Deleting a local comic means that it's no longer available, thus both favorite and history should be deleted.
    if (c.comicType == ComicType.local) {
      if (HistoryManager().find(c.id, c.comicType) != null) {
        HistoryManager().remove(c.id, c.comicType);
      }
      var folders = LocalFavoritesManager().find(c.id, c.comicType);
      for (var f in folders) {
        LocalFavoritesManager().deleteComicWithId(f, c.id, c.comicType);
      }
    }
    remove(c.id, c.comicType);
    notifyListeners();
  }

  void deleteComicChapters(LocalComic c, List<String> chapters) {
    if (chapters.isEmpty) {
      return;
    }
    var newDownloadedChapters = c.downloadedChapters
        .where((e) => !chapters.contains(e))
        .toList();
    if (newDownloadedChapters.isNotEmpty) {
      _db.execute(
        'UPDATE comics SET downloadedChapters = ? WHERE id = ? AND comic_type = ?;',
        [jsonEncode(newDownloadedChapters), c.id, c.comicType.value],
      );
    } else {
      _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
        c.id,
        c.comicType.value,
      ]);
    }
    var shouldRemovedDirs = <Directory>[];
    for (var chapter in chapters) {
      var dir = Directory(
        FilePath.join(c.baseDir, getChapterDirectoryName(chapter)),
      );
      if (dir.existsSync()) {
        shouldRemovedDirs.add(dir);
      }
    }
    if (shouldRemovedDirs.isNotEmpty) {
      _deleteDirectories(shouldRemovedDirs);
    }
    notifyListeners();
  }

  void batchDeleteComics(
    List<LocalComic> comics, [
    bool removeFileOnDisk = true,
    bool removeFavoriteAndHistory = true,
  ]) {
    if (comics.isEmpty) {
      return;
    }

    var shouldRemovedDirs = <Directory>[];
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (var c in comics) {
        if (removeFileOnDisk) {
          var dir = Directory(c.baseDir);
          if (dir.existsSync()) {
            shouldRemovedDirs.add(dir);
          }
        }
        _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
          c.id,
          c.comicType.value,
        ]);
      }
    } catch (e, s) {
      Log.error("LocalManager", "Failed to batch delete comics: $e", s);
      _db.execute('ROLLBACK;');
      return;
    }
    _db.execute('COMMIT;');

    var comicIDs = comics.map((e) => ComicID(e.comicType, e.id)).toList();

    if (removeFavoriteAndHistory) {
      LocalFavoritesManager().batchDeleteComicsInAllFolders(comicIDs);
      HistoryManager().batchDeleteHistories(comicIDs);
    }

    notifyListeners();

    if (removeFileOnDisk) {
      _deleteDirectories(shouldRemovedDirs);
    }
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

enum LocalSortType {
  name("name"),
  timeAsc("time_asc"),
  timeDesc("time_desc");

  final String value;

  const LocalSortType(this.value);

  static LocalSortType fromString(String value) {
    for (var type in values) {
      if (type.value == value) {
        return type;
      }
    }
    return name;
  }
}
