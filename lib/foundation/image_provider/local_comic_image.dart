import 'dart:async' show Future;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:path/path.dart' as p;
import 'base_image_provider.dart';
import 'local_comic_image.dart' as image_provider;

/// 图片扩展名白名单（导入的 CBZ / 文件夹漫画里只认这些）。
const _kImageExts = {
  "jpg",
  "jpeg",
  "jpe",
  "png",
  "webp",
  "gif",
  "bmp",
  "avif",
};

/// 扩展名判定。
///
/// 注意 `p.extension()` 返回的是**带点**的 `.png`，白名单里是没有点的，
/// 直接 `contains` 永远为 false —— 封面查找会静默返回「找不到」。
bool _isImageName(String name) {
  final ext = p.extension(name).toLowerCase();
  return _kImageExts.contains(ext.startsWith('.') ? ext.substring(1) : ext);
}

/// 天然序比较：`ch2` 要排在 `ch10` 前面。
///
/// 章节目录名是 `ch1`、`ch2`……`ch10`，纯字典序会把 `ch10` 排到 `ch2` 之前，
/// 挑出来的「封面」就成了第十章的第一页。
int _naturalCompare(String a, String b) {
  final re = RegExp(r'\d+|\D+');
  final ta = re.allMatches(a).map((m) => m.group(0)!).toList();
  final tb = re.allMatches(b).map((m) => m.group(0)!).toList();
  final n = ta.length < tb.length ? ta.length : tb.length;
  for (var i = 0; i < n; i++) {
    final x = ta[i];
    final y = tb[i];
    final xi = int.tryParse(x);
    final yi = int.tryParse(y);
    if (xi != null && yi != null) {
      if (xi != yi) return xi.compareTo(yi);
    } else {
      final c = x.toLowerCase().compareTo(y.toLowerCase());
      if (c != 0) return c;
    }
  }
  return ta.length.compareTo(tb.length);
}

class LocalComicImageProvider
    extends BaseImageProvider<image_provider.LocalComicImageProvider> {
  /// Image provider for normal image.
  ///
  /// [url] is the url of the image. Local file path is also supported.
  const LocalComicImageProvider(this.comic);

  final LocalComic comic;

  /// 封面路径解析结果缓存：目录遍历要走平台通道（SAF 目录尤其慢），
  /// 而同一个漫画的封面在一次会话里不会变，没必要每次重建卡片都扫一遍。
  ///
  /// 缓存的是 [File] 实例而不是路径：SAF 目录的路径拿 dart:io 的
  /// `File(...)` 重新构造是打不开的，只有 [AndroidFile] 本体带着 descriptor。
  static final Map<String, File?> _coverPathCache = {};

  /// 在目录树里定位封面文件。
  ///
  /// 规则：**真封面（`cover.*`）优先**，否则取「天然序第一张图」。
  ///
  /// 必须递归遍历，不能只看一层：CBZ / 文件夹导入的目录是
  /// `漫画名/章节/页码.png`，旧实现只看根目录 + 第一层子目录，两层结构直接
  /// 找不到图（真机反馈「历史里本地漫画的封面裂了」）；即便找到，靠
  /// `dir.list()` 的返回顺序会挑到 `ch2/002.png` 这种**内页**，封面自然
  /// 「是错误的」。按路径天然序排一遍才能稳定拿到 `ch1/001.png`。
  static Future<File?> _locateCover(LocalComic comic) async {
    final cacheKey = "${comic.id}@${comic.baseDir}";
    if (_coverPathCache.containsKey(cacheKey)) {
      return _coverPathCache[cacheKey];
    }

    final dir = comic.directoryHandle;
    if (!await dir.exists()) return null;

    File? explicitCover;
    final images = <File>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!_isImageName(name)) continue;
      if (p.basenameWithoutExtension(name).toLowerCase() == 'cover') {
        explicitCover ??= entity;
        continue;
      }
      images.add(entity);
    }

    File? result = explicitCover;
    if (result == null && images.isNotEmpty) {
      images.sort((a, b) => _naturalCompare(a.path, b.path));
      result = images.first;
    }
    _coverPathCache[cacheKey] = result;
    return result;
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    // SAF 树里的漫画（`android://` / `content://`）必须用平台句柄：
    // dart:io 的 File/Directory 打不开这种路径，exists() 恒为 false。
    File? file = comic.coverFileHandle;
    if (!await file.exists()) {
      file = await _locateCover(comic);
    }
    // Fallback: try app-level covers directory (used after backup restore,
    // when the original comic directory or per-comic cover file is missing).
    if (file == null || !await file.exists()) {
      final coversDir = Directory(p.join(App.dataPath, 'covers'));
      if (await coversDir.exists()) {
        // Match patterns: {sourceKey}_{id}.* , {id}.* , cover_{id}.*
        final candidates = [
          '${comic.sourceKey}_${comic.id}',
          comic.id,
          'cover_${comic.id}',
          comic.cover,
        ];
        for (final prefix in candidates) {
          if (prefix.isEmpty) continue;
          await for (var entity in coversDir.list()) {
            if (entity is File &&
                entity.name.startsWith(prefix) &&
                _isImageName(entity.name)) {
              file = entity;
              break;
            }
          }
          if (file != null) break;
        }
      }
    }
    if (file == null) {
      throw "Error: Cover not found.";
    }
    checkStop();
    var data = await file.readAsBytes();
    if (data.isEmpty) {
      throw "Exception: Empty file(${file.path}).";
    }
    return data;
  }

  @override
  Future<LocalComicImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key => "local${comic.id}${comic.comicType.value}";
}
