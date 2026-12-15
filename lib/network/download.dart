import 'dart:async';
import 'dart:isolate';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/widgets.dart' show ChangeNotifier;
import 'package:flutter_saf/flutter_saf.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/foundation/res.dart';
import 'package:kong_comic/network/images.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/file_type.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:archive/archive.dart' hide ZipFile;
import 'package:path/path.dart' as p;
import 'package:zip_flutter/zip_flutter.dart';

import 'package:kong_comic/utils/translations.dart';
import 'file_downloader.dart';

abstract class DownloadTask with ChangeNotifier {
  /// 0-1
  double get progress;

  bool get isError;

  bool get isPaused;

  /// bytes per second
  int get speed;

  void cancel();

  void pause();

  void resume();

  String get title;

  String? get cover;

  String get message;

  /// root path for the comic. If null, the task is not scheduled.
  String? path;

  /// Whether the user explicitly paused this task.
  ///
  /// This is deliberately separate from [isPaused], which is simply
  /// `!_isRunning` and is therefore *also* true for a task that has been queued
  /// but not started yet. Queue management uses this flag instead of [isPaused]
  /// so that adding a new download actually starts it, while a task the user
  /// paused on purpose is never resumed behind their back.
  bool pausedByUser = false;

  /// convert current state to json, which can be used to restore the task
  Map<String, dynamic> toJson();

  LocalComic toLocalComic();

  String get id;

  ComicType get comicType;

  static DownloadTask? fromJson(Map<String, dynamic> json) {
    switch (json["type"]) {
      case "ImagesDownloadTask":
        return ImagesDownloadTask.fromJson(json);
      case "ArchiveDownloadTask":
        // toJson 一直在写这一类，但工厂没有对应分支，整包下载中杀进程后
        // 任务会被静默丢弃（只剩 App.dataPath 里的半截 zip）。
        try {
          return ArchiveDownloadTask.fromJson(json);
        } catch (e, s) {
          Log.error("Download", "Failed to restore archive task: $e", s);
          return null;
        }
      default:
        return null;
    }
  }

  @override
  bool operator ==(Object other) {
    return other is DownloadTask &&
        other.id == id &&
        other.comicType == comicType;
  }

  @override
  int get hashCode => Object.hash(id, comicType);
}

class ImagesDownloadTask extends DownloadTask with _TransferSpeedMixin {
  final ComicSource source;

  final String comicId;

  /// comic details. If null, the comic details will be fetched from the source.
  ComicDetails? comic;

  /// chapters to download. If null, all chapters will be downloaded.
  final List<String>? chapters;

  @override
  String get id => comicId;

  @override
  ComicType get comicType => ComicType(source.key.hashCode);

  String? comicTitle;

  ImagesDownloadTask({
    required this.source,
    required this.comicId,
    this.comic,
    this.chapters,
    this.comicTitle,
  });

  @override
  void cancel() {
    _isRunning = false;
    stopRecorder();
    LocalManager().removeTask(this);
    var local = LocalManager().find(id, comicType);
    if (path != null) {
      if (local == null) {
        Future.sync(() async {
          var tasks = this.tasks.values.toList();
          for (var i = 0; i < tasks.length; i++) {
            if (!tasks[i].isComplete) {
              tasks[i].cancel();
              await tasks[i].wait();
            }
          }
          try {
            await Directory(path!).delete(recursive: true);
          } catch (e) {
            Log.error("Download", "Failed to delete directory: $e");
          }
        });
      } else if (chapters != null) {
        Future.sync(() async {
          for (var c in chapters!) {
            var dir = Directory(FilePath.join(path!, c));
            if (await dir.exists()) {
              await dir.delete(recursive: true);
            }
          }
        });
      } else {
        // 单行本（无章节）重下时中途取消：上面两个分支都不成立，半截图片会
        // 留在原目录里并被后续「已下载」判定当成合法页读出，顺序错乱。
        Future.sync(() async {
          try {
            await Directory(path!).delete(recursive: true);
          } catch (e) {
            Log.error("Download", "Failed to delete directory: $e");
          }
        });
      }
    }
  }

  @override
  String? get cover => _cover ?? comic?.cover;

  @override
  String get message => _message;

  @override
  void pause() {
    if (isPaused) {
      return;
    }
    pausedByUser = true;
    _isRunning = false;
    _message = "Paused".tl;
    _currentSpeed = 0;
    var shouldMove = <int>[];
    for (var entry in tasks.entries) {
      if (!entry.value.isComplete) {
        entry.value.cancel();
        shouldMove.add(entry.key);
      }
    }
    for (var i in shouldMove) {
      tasks.remove(i);
    }
    stopRecorder();
    notifyListeners();
  }

  @override
  double get progress => _totalCount == 0 ? 0 : _downloadedCount / _totalCount;

  bool _isRunning = false;

  bool _isError = false;

  String _message = "Fetching comic info...".tl;

  String? _cover;

  /// All images to download, key is chapter name
  Map<String, List<String>>? _images;

  /// Downloaded image count
  int _downloadedCount = 0;

  /// Total image count
  int _totalCount = 0;

  /// Current downloading image index
  int _index = 0;

  /// Current downloading chapter, index of [_images]
  int _chapter = 0;

  var tasks = <int, _ImageDownloadWrapper>{};

  /// 当前任务是否撞到源站 429 限流。一旦触发，临时把本任务并发压到 1，
  /// 不改用户全局设置、不拖慢正常源，避免并发把限流图床直接打死。
  bool _rateLimited = false;

  void markRateLimited() {
    if (_rateLimited) return;
    _rateLimited = true;
    Log.warning(
      "Download",
      "HTTP 429 detected for ${source.name}, throttling concurrency to 1",
    );
  }

  int get _maxConcurrentTasks {
    final overrides = appdata.settings["sourceDownloadThreads"];
    final override = overrides is Map ? overrides[source.key] : null;
    final raw = override is num
        ? override
        : (appdata.settings["downloadThreads"] as num);
    final configured = raw.toInt().clamp(1, 16);
    return _rateLimited ? 1 : configured;
  }

  void _scheduleTasks() {
    if (_images == null) return;
    var images = _images![_images!.keys.elementAt(_chapter)]!;
    var downloading = 0;
    for (var i = _index; i < images.length; i++) {
      if (downloading >= _maxConcurrentTasks) {
        return;
      }
      if (tasks[i] != null) {
        if (!tasks[i]!.isComplete) {
          downloading++;
        }
        if (tasks[i]!.error == null) {
          continue;
        }
      }
      Directory saveTo;
      if (comic!.chapters != null) {
        saveTo = Directory(
          FilePath.join(
            path!,
            LocalManager.getChapterDirectoryName(
              _images!.keys.elementAt(_chapter),
            ),
          ),
        );
        if (!saveTo.existsSync()) {
          saveTo.createSync(recursive: true);
        }
      } else {
        saveTo = Directory(path!);
      }
      var task = _ImageDownloadWrapper(
        this,
        _images!.keys.elementAt(_chapter),
        images[i],
        saveTo,
        i,
      );
      tasks[i] = task;
      task.wait().then((task) {
        if (task.isComplete) {
          _scheduleTasks();
        }
      });
      downloading++;
    }
  }

  @override
  void resume() async {
    if (_isRunning) return;
    _isError = false;
    _message = "Resuming...".tl;
    _isRunning = true;
    pausedByUser = false;
    notifyListeners();
    runRecorder();

    if (comic == null) {
      _message = "Fetching comic info...".tl;
      notifyListeners();
      var res = await _runWithRetry(() async {
        var r = await source.loadComicInfo!(comicId);
        if (r.error) {
          // 源返回 {error: true} 但没给原因时 errorMessage 为空，强解包会抛
          // 「Null check operator used on a null value」——用户看到的就是这句
          // 技术串，既不知道是源的问题也没法处理。
          throw r.errorMessage ?? sourceReturnedNothingError();
        } else {
          return r.data;
        }
      });
      if (!_isRunning) {
        return;
      }
      if (res.error) {
        _setError("${"Error".tl}: ${friendlySourceError(res.errorMessage)}");
        return;
      } else {
        comic = res.data;
      }
    }

    if (path == null) {
      try {
        var dir = await LocalManager().findValidDirectory(
          comicId,
          comicType,
          comic!.title,
        );
        if (!(await dir.exists())) {
          await dir.create();
        }
        path = dir.path;
      } catch (e, s) {
        Log.error("Download", e.toString(), s);
        _setError("${"Error".tl}: $e");
        return;
      }
    }

    await LocalManager().saveCurrentDownloadingTasks();

    if (_cover == null) {
      _message = "Downloading cover...".tl;
      notifyListeners();
      var res = await _runWithRetry(() async {
        Uint8List? data;
        await for (var progress in ImageDownloader.loadThumbnail(
          comic!.cover,
          source.key,
        )) {
          if (progress.imageBytes != null) {
            data = progress.imageBytes;
          }
        }
        if (data == null) {
          throw "Failed to download cover";
        }
        var fileType = detectFileType(data);
        var file = File(FilePath.join(path!, "cover${fileType.ext}"));
        await file.writeAsBytes(data);
        return "file://${file.path}";
      });
      if (res.error) {
        Log.error("Download", res.errorMessage ?? "");
        _setError("${"Error".tl}: ${friendlySourceError(res.errorMessage)}");
        return;
      } else {
        _cover = res.data;
        notifyListeners();
      }
      await LocalManager().saveCurrentDownloadingTasks();
    }

    if (_images == null) {
      if (comic!.chapters == null) {
        _message = "Fetching image list...".tl;
        notifyListeners();
        var res = await _runWithRetry(() async {
          var r = await source.loadComicPages!(comicId, null);
          if (r.error) {
            throw r.errorMessage ?? sourceReturnedNothingError();
          } else {
            return r.data;
          }
        });
        if (!_isRunning) {
          return;
        }
        if (res.error) {
          Log.error("Download", res.errorMessage ?? "");
          _setError("${"Error".tl}: ${friendlySourceError(res.errorMessage)}");
          return;
        } else {
          _images = {'': res.data};
          _totalCount = _images!['']!.length;
        }
      } else {
        _images = {};
        _totalCount = 0;
        int cpCount = 0;
        int totalCpCount =
            chapters?.length ?? comic!.chapters!.allChapters.length;
        for (var i in comic!.chapters!.allChapters.keys) {
          if (chapters != null && !chapters!.contains(i)) {
            continue;
          }
          if (_images![i] != null) {
            _totalCount += _images![i]!.length;
            continue;
          }
          _message = "${"Fetching image list".tl} ($cpCount/$totalCpCount)...";
          notifyListeners();
          var res = await _runWithRetry(() async {
            var r = await source.loadComicPages!(comicId, i);
            if (r.error) {
              throw r.errorMessage ?? sourceReturnedNothingError();
            } else {
              return r.data;
            }
          });
          if (!_isRunning) {
            return;
          }
          if (res.error) {
            Log.error("Download", res.errorMessage ?? "");
            _setError(
              "${"Error".tl}: ${friendlySourceError(res.errorMessage)}",
            );
            return;
          } else {
            _images![i] = res.data;
            _totalCount += _images![i]!.length;
          }
        }
      }
      _message = "$_downloadedCount/$_totalCount";
      notifyListeners();
      await LocalManager().saveCurrentDownloadingTasks();
    }

    if (_images == null) return;
    while (_chapter < _images!.length) {
      var images = _images![_images!.keys.elementAt(_chapter)]!;
      tasks.clear();
      while (_index < images.length) {
        _scheduleTasks();
        var task = tasks[_index]!;
        await task.wait();
        if (isPaused) {
          return;
        }
        if (task.error != null) {
          Log.error("Download", task.error.toString());
          _setError("${"Error".tl}: ${task.error}");
          return;
        }
        _index++;
        _downloadedCount++;
        _message = "$_downloadedCount/$_totalCount";
        await LocalManager().saveCurrentDownloadingTasks();
      }
      _index = 0;
      _chapter++;
    }

    // Package downloaded chapters as CBZ if enabled
    if (appdata.settings['saveAsCbz'] == true) {
      // Zipping happens after the last image finished, so the progress bar is
      // already at 100%. Without a status change the task looks frozen for
      // the (potentially several) seconds the archive takes to build.
      _message = "Packaging...".tl;
      notifyListeners();
      // Sanitize the manga title once and use it as the CBZ filename prefix,
      // matching the "漫画名 + 章节名" naming convention so files stay
      // recognizable when copied out of the per-comic folder.
      final mangaName = sanitizeFileName(comic?.title ?? comicTitle ?? "Comic");
      if (comic!.chapters != null) {
        // 多章节模式：每个章节文件夹打包为单独的 .cbz
        for (var chapterId in (chapters ?? comic!.chapters!.allChapters.keys)) {
          var chapterDir = Directory(
            FilePath.join(
              path!,
              LocalManager.getChapterDirectoryName(chapterId),
            ),
          );
          if (!await chapterDir.exists()) continue;
          // allChapters: Map<chapterId, chapterTitle>
          // 用 .keys 拿到的是 ID（如 1221144），CBZ 名要用人能看懂的章节标题
          final chapterTitle =
              comic!.chapters!.allChapters[chapterId] ?? chapterId;
          final chapterName = LocalManager.getChapterDirectoryName(
            chapterTitle,
          );
          final cbzFileName = '$mangaName - $chapterName.cbz';
          var cbzPath = FilePath.join(p.dirname(chapterDir.path), cbzFileName);
          try {
            final bytes = await _buildCbzFromDir(chapterDir);
            await _writeCbzBytes(cbzPath, bytes);
          } catch (e, s) {
            Log.error("Download", "Failed to package chapter as CBZ: $e\n$s");
          }
        }
      } else {
        // 单章节模式（单行本）：整个下载目录打包为一个 .cbz
        var dir = Directory(path!);
        if (await dir.exists()) {
          final cbzFileName = '$mangaName.cbz';
          var cbzPath = FilePath.join(p.dirname(dir.path), cbzFileName);
          try {
            final bytes = await _buildCbzFromDir(dir);
            await _writeCbzBytes(cbzPath, bytes);
          } catch (e, s) {
            Log.error(
              "Download",
              "Failed to package single chapter as CBZ: $e\n$s",
            );
          }
        }
      }
    }

    LocalManager().completeTask(this);
    stopRecorder();
  }

  @override
  void onNextSecond(Timer t) {
    notifyListeners();
    super.onNextSecond(t);
  }

  void _setError(String message) {
    _isRunning = false;
    _isError = true;
    _message = message;
    notifyListeners();
    stopRecorder();
  }

  @override
  int get speed => currentSpeed;

  @override
  String get title => comic?.title ?? comicTitle ?? "Loading...";

  @override
  Map<String, dynamic> toJson() {
    return {
      "type": "ImagesDownloadTask",
      "source": source.key,
      "comicId": comicId,
      "comic": comic?.toJson(),
      "chapters": chapters,
      "path": path,
      "cover": _cover,
      "images": _images,
      "downloadedCount": _downloadedCount,
      "totalCount": _totalCount,
      "index": _index,
      "chapter": _chapter,
      "pausedByUser": pausedByUser,
    };
  }

  static ImagesDownloadTask? fromJson(Map<String, dynamic> json) {
    if (json["type"] != "ImagesDownloadTask") {
      return null;
    }

    final source = ComicSource.find(json["source"]);
    if (source == null) {
      // The comic source has been uninstalled; drop this persisted task
      // instead of crashing at app startup while loading downloads.
      return null;
    }

    Map<String, List<String>>? images;
    if (json["images"] != null) {
      images = {};
      for (var entry in json["images"].entries) {
        images[entry.key] = List<String>.from(entry.value);
      }
    }

    return ImagesDownloadTask(
        source: source,
        comicId: json["comicId"],
        comic: json["comic"] == null
            ? null
            : ComicDetails.fromJson(json["comic"]),
        chapters: ListOrNull.from(json["chapters"]),
      )
      ..path = json["path"]
      .._cover = json["cover"]
      .._images = images
      .._downloadedCount = (json["downloadedCount"] as num?)?.toInt() ?? 0
      .._totalCount = (json["totalCount"] as num?)?.toInt() ?? 0
      .._index = (json["index"] as num?)?.toInt() ?? 0
      .._chapter = (json["chapter"] as num?)?.toInt() ?? 0
      ..pausedByUser = json["pausedByUser"] == true;
  }

  @override
  bool get isError => _isError;

  @override
  bool get isPaused => !_isRunning;

  @override
  LocalComic toLocalComic() {
    return LocalComic(
      id: comic!.id,
      title: title,
      subtitle: comic!.subTitle ?? '',
      tags: comic!.tags.entries.expand((e) {
        return e.value.map((v) => "${e.key}:$v");
      }).toList(),
      // SAF 目录必须存完整 URI：LocalComic.baseDir 只在「路径含 /」时才
      // 直接采用 directory 字段，存成 basename 会把封面指到 app 私有目录。
      directory: _isSafPath(path!) ? path! : Directory(path!).name,
      chapters: comic!.chapters,
      cover: File(_cover!.split("file://").last).name,
      comicType: ComicType(source.key.hashCode),
      downloadedChapters: chapters ?? comic?.chapters?.ids.toList() ?? [],
      createdAt: DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is ImagesDownloadTask) {
      return other.comicId == comicId && other.source.key == source.key;
    }
    return false;
  }

  @override
  int get hashCode => Object.hash(comicId, source.key);
}

Future<Res<T>> _runWithRetry<T>(
  Future<T> Function() task, {
  int retry = 3,
}) async {
  for (var i = 0; i < retry; i++) {
    try {
      return Res(await task());
    } catch (e) {
      if (i == retry - 1) {
        return Res.error(e.toString());
      }
      await Future.delayed(Duration(seconds: i + 1));
    }
  }
  throw UnimplementedError();
}

class _ImageDownloadWrapper {
  final ImagesDownloadTask task;

  final String chapter;

  final int index;

  final String image;

  final Directory saveTo;

  _ImageDownloadWrapper(
    this.task,
    this.chapter,
    this.image,
    this.saveTo,
    this.index,
  ) {
    start();
  }

  bool isComplete = false;

  String? error;

  bool isCancelled = false;

  void cancel() {
    if (isCancelled) return;
    isCancelled = true;
    // start() 在 isCancelled 时是直接 return，不会走到 complete 分支。
    // 若这里不把等待者唤醒，cancel() 里的 `await tasks[i].wait()` 会永久挂起，
    // 后面删半截目录、pause/resume 的协程都会一起卡死。
    for (var c in completers) {
      if (!c.isCompleted) c.complete(this);
    }
    completers.clear();
  }

  var completers = <Completer<_ImageDownloadWrapper>>[];

  var retry = 3;

  void start() async {
    int lastBytes = 0;
    try {
      await for (var p in ImageDownloader.loadComicImageUnwrapped(
        image,
        task.source.key,
        task.comicId,
        chapter,
      )) {
        if (isCancelled) {
          return;
        }
        task.onData(p.currentBytes - lastBytes);
        lastBytes = p.currentBytes;
        if (p.imageBytes != null) {
          var fileType = detectFileType(p.imageBytes!);
          var file = saveTo.joinFile("$index${fileType.ext}");
          await file.writeAsBytes(p.imageBytes!);
          isComplete = true;
          for (var c in completers) {
            c.complete(this);
          }
          completers.clear();
        }
      }
    } catch (e, s) {
      if (isCancelled) {
        return;
      }
      Log.error("Download", e.toString(), s);
      final isRateLimited =
          e is DioException && e.response?.statusCode == 429;
      if (isRateLimited) {
        task.markRateLimited();
      }
      retry--;
      if (retry > 0) {
        // 429 限流（如哔哩漫画图床）或临时抖动时做指数退避，避免 0ms 重试把限流打死。
        final attempt = 3 - retry;
        final delay = Duration(
          milliseconds: isRateLimited ? 2000 * attempt : 600 * attempt,
        );
        await Future<void>.delayed(delay);
        if (isCancelled) {
          return;
        }
        start();
        return;
      }
      error = e.toString();
      for (var c in completers) {
        if (!c.isCompleted) {
          c.complete(this);
        }
      }
    }
  }

  Future<_ImageDownloadWrapper> wait() {
    if (isComplete || isCancelled) {
      return Future.value(this);
    }
    var c = Completer<_ImageDownloadWrapper>();
    completers.add(c);
    return c.future;
  }
}

abstract mixin class _TransferSpeedMixin {
  int _bytesSinceLastSecond = 0;

  int _currentSpeed = 0;

  int get currentSpeed => _currentSpeed;

  Timer? timer;

  void onData(int length) {
    if (timer == null) return;
    if (length < 0) {
      return;
    }
    _bytesSinceLastSecond += length;
  }

  void onNextSecond(Timer t) {
    _currentSpeed = _bytesSinceLastSecond;
    _bytesSinceLastSecond = 0;
  }

  void runRecorder() {
    if (timer != null) {
      timer!.cancel();
    }
    _bytesSinceLastSecond = 0;
    timer = Timer.periodic(const Duration(seconds: 1), onNextSecond);
  }

  void stopRecorder() {
    timer?.cancel();
    timer = null;
    _currentSpeed = 0;
    _bytesSinceLastSecond = 0;
  }
}

class ArchiveDownloadTask extends DownloadTask {
  final String archiveUrl;

  final ComicDetails comic;

  late ComicSource source;

  /// Download comic by archive url
  ///
  /// Currently only support zip file and comics without chapters
  ArchiveDownloadTask(this.archiveUrl, this.comic) {
    source =
        ComicSource.find(comic.sourceKey) ??
        (throw Exception(
          'Download failed: source not found for ${comic.sourceKey}',
        ));
  }

  FileDownloader? _downloader;

  String _message = "Fetching comic info...".tl;

  bool _isRunning = false;

  bool _isError = false;

  void _setError(String message) {
    _isRunning = false;
    _isError = true;
    _message = message;
    notifyListeners();
    Log.error("Download", message);
  }

  @override
  void cancel() async {
    _isRunning = false;
    await _downloader?.stop();
    if (path != null) {
      Directory(path!).deleteIgnoreError(recursive: true);
    }
    path = null;
    LocalManager().removeTask(this);
  }

  @override
  ComicType get comicType => ComicType(source.key.hashCode);

  @override
  String? get cover => comic.cover;

  @override
  String get id => comic.id;

  @override
  bool get isError => _isError;

  @override
  bool get isPaused => !_isRunning;

  @override
  String get message => _message;

  int _currentBytes = 0;

  int _expectedBytes = 0;

  int _speed = 0;

  @override
  void pause() {
    _isRunning = false;
    pausedByUser = true;
    _message = "Paused".tl;
    _downloader?.stop();
    notifyListeners();
  }

  @override
  double get progress =>
      _expectedBytes == 0 ? 0 : _currentBytes / _expectedBytes;

  @override
  void resume() async {
    if (_isRunning) {
      return;
    }
    _isError = false;
    _isRunning = true;
    pausedByUser = false;
    notifyListeners();
    _message = "Downloading...".tl;

    if (path == null) {
      var dir = await LocalManager().findValidDirectory(
        comic.id,
        comicType,
        comic.title,
      );
      if (!(await dir.exists())) {
        try {
          await dir.create();
        } catch (e) {
          _setError("${"Error".tl}: $e");
          return;
        }
      }
      path = dir.path;
    }

    var archiveFile = File(
      FilePath.join(App.dataPath, "archive_downloading.zip"),
    );

    Log.info("Download", "Downloading $archiveUrl");

    _downloader = FileDownloader(archiveUrl, archiveFile.path);

    bool isDownloaded = false;

    try {
      await for (var status in _downloader!.start()) {
        _currentBytes = status.downloadedBytes;
        _expectedBytes = status.totalBytes;
        _message =
            "${bytesToReadableString(_currentBytes)}/${bytesToReadableString(_expectedBytes)}";
        _speed = status.bytesPerSecond;
        isDownloaded = status.isFinished;
        notifyListeners();
      }
    } catch (e) {
      _setError("${"Error".tl}: $e");
      return;
    }

    if (!_isRunning) {
      return;
    }

    if (!isDownloaded) {
      _setError("${"Error".tl}: ${"Download failed".tl}");
      return;
    }

    try {
      await _extractArchive(archiveFile.path, path!);
    } catch (e) {
      _setError("${"Failed to extract archive".tl}: $e");
      return;
    }

    await archiveFile.deleteIgnoreError();

    LocalManager().completeTask(this);
  }

  static Future<void> _extractArchive(String archive, String outDir) async {
    var out = Directory(outDir);
    if (out is AndroidDirectory) {
      // Saf directory can't be accessed by native code.
      var cacheDir = FilePath.join(App.cachePath, "archive_downloading");
      Directory(cacheDir).forceCreateSync();
      await Isolate.run(() {
        ZipFile.openAndExtract(archive, cacheDir);
      });
      await copyDirectoryIsolate(Directory(cacheDir), Directory(outDir));
      await Directory(cacheDir).deleteIgnoreError(recursive: true);
    } else {
      await Isolate.run(() {
        ZipFile.openAndExtract(archive, outDir);
      });
    }
  }

  @override
  int get speed => _speed;

  @override
  String get title => comic.title;

  @override
  Map<String, dynamic> toJson() {
    return {
      "type": "ArchiveDownloadTask",
      "archiveUrl": archiveUrl,
      "comic": comic.toJson(),
      "path": path,
      "pausedByUser": pausedByUser,
    };
  }

  static ArchiveDownloadTask? fromJson(Map<String, dynamic> json) {
    if (json["type"] != "ArchiveDownloadTask") {
      return null;
    }
    return ArchiveDownloadTask(
        json["archiveUrl"],
        ComicDetails.fromJson(json["comic"]),
      )
      ..path = json["path"]
      ..pausedByUser = json["pausedByUser"] == true;
  }

  String _findCover() {
    // 下载目录可能落在 SAF 树里（用户在设置里选了外部目录）：dart:io 的
    // Directory 打不开 `android://` / `content://`，listSync() 直接抛，
    // 于是 cover 恒为空 —— 本地页和历史页这条记录就永远没有封面。
    var files = _dirHandle(path!).listSync();
    for (var f in files) {
      if (f.name.startsWith('cover')) {
        return f.name;
      }
    }
    if (files.isEmpty) return '';
    files.sort((a, b) {
      return a.name.compareTo(b.name);
    });
    return files.first.name;
  }

  @override
  LocalComic toLocalComic() {
    return LocalComic(
      id: comic.id,
      title: title,
      subtitle: comic.subTitle ?? '',
      tags: comic.tags.entries.expand((e) {
        return e.value.map((v) => "${e.key}:$v");
      }).toList(),
      // SAF 目录必须存完整 URI：LocalComic.baseDir 只在「路径含 /」时才
      // 直接采用 directory 字段，存成 basename 会把封面指到 app 私有目录。
      directory: _isSafPath(path!) ? path! : Directory(path!).name,
      chapters: null,
      cover: _findCover(),
      comicType: ComicType(source.key.hashCode),
      downloadedChapters: [],
      createdAt: DateTime.now(),
    );
  }
}

/// 路径是否指向 SAF 树（用户把下载目录设在外部目录时就是这种）。
bool _isSafPath(String path) =>
    path.startsWith("android://") || path.startsWith("content://");

/// SAF 路径换成平台 Directory（[AndroidDirectory] implements [Directory]），
/// 普通路径仍走 dart:io —— dart:io 打不开 SAF 树。
Directory _dirHandle(String path) => _isSafPath(path)
    ? (AndroidDirectory.fromPathSync(path) ?? Directory(path))
    : Directory(path);

/// Build a CBZ (zip) archive in memory from a directory's contents.
///
/// Replaces `ZipFile.compressFolderAsync` which is backed by `dart:io` and
/// cannot write to SAF tree URIs (e.g. `android://primary:Download/...`).
///
/// 三处关键取舍（真机反馈「打包时整个 App 卡死，进度条停在 100% 点不动」）：
/// 1. **不压缩**：CBZ 里全是 jpg / png / webp，本身就是压缩流，再 deflate
///    一遍体积几乎不变，耗时却是 STORE 模式的十倍以上。全部用
///    [ArchiveFile.noCompress] 原样存。
/// 2. **编码进后台 isolate**：`ZipEncoder` 是纯同步 CPU 计算。以前跑在 UI
///    isolate 上，一章几十 MB 的图能把界面冻住十几秒，连「打包中」这行字
///    都刷不出来。
/// 3. **写盘异步**：普通路径改用 `File.writeAsBytes`，`writeAsBytesSync`
///    同步写几十 MB 同样卡主线程。
///
/// 不走 `zip_flutter` 的 `compressFolderAsync`：它虽然原生多线程，但只能写
/// `dart:io` 路径，写不进 SAF 树。
Future<Uint8List> _buildCbzFromDir(Directory dir) async {
  // 后台 isolate 只接收字符串路径，不传 Directory 对象（SAF 目录在下载阶段
  // 已经映射成普通缓存目录，这里拿到的都是真实文件路径）。
  final root = dir.path;
  return Isolate.run(() => _encodeDirToCbz(root));
}

/// 在后台 isolate 内执行：递归读目录 → STORE 打包 → 返回 zip 字节。
///
/// 条目顺序沿用文件系统遍历顺序（即下载时的写入顺序）。**不要按字典序
/// 排序**：`1.jpg` 会排到 `10.jpg` 后面，阅读器里的页序就乱了。
Uint8List _encodeDirToCbz(String root) {
  final archive = Archive();

  void addEntries(Directory d, String prefix) {
    for (final entity in d.listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      final entryPath = prefix.isEmpty ? name : '$prefix/$name';
      if (entity is File) {
        final bytes = entity.readAsBytesSync();
        archive.addFile(ArchiveFile.noCompress(entryPath, bytes.length, bytes));
      } else if (entity is Directory) {
        addEntries(entity, entryPath);
      }
    }
  }

  addEntries(Directory(root), '');
  return ZipEncoder().encodeBytes(archive);
}

/// Write a CBZ byte buffer to [cbzPath], routing through AndroidFile so SAF
/// tree URIs work the same as plain paths.
Future<void> _writeCbzBytes(String cbzPath, Uint8List bytes) async {
  final isSaf =
      cbzPath.startsWith('content://') || cbzPath.startsWith('android://');
  if (isSaf) {
    var safFile = AndroidFile.fromPathSync(cbzPath);
    if (safFile == null) {
      // File doesn't exist yet: ensure the parent directory exists in the
      // SAF tree, then re-resolve so writeAsBytesSync has a valid descriptor.
      final parent = AndroidDirectory.fromPathSync(p.dirname(cbzPath));
      parent?.createSync(recursive: true);
      safFile = AndroidFile.fromPathSync(cbzPath);
    }
    // SAF 写入只能走平台通道、没法丢进 isolate。写之前先让出一帧，
    // 保证「打包中」那行状态能先渲染出来，用户不会看到界面凭空僵住。
    await Future.delayed(Duration.zero);
    safFile?.writeAsBytesSync(bytes);
  } else {
    await File(cbzPath).writeAsBytes(bytes, flush: true);
  }
}
