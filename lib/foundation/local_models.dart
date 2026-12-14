part of 'local.dart';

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
