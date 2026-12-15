import 'dart:async' show Future, unawaited;
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/network/images.dart';
import 'package:kong_comic/utils/io.dart';
import 'base_image_provider.dart';
import 'cached_image.dart' as image_provider;

class CachedImageProvider
    extends BaseImageProvider<image_provider.CachedImageProvider> {
  /// Image provider for normal image.
  ///
  /// [url] is the url of the image. Local file path is also supported.
  const CachedImageProvider(
    this.url, {
    this.headers,
    this.sourceKey,
    this.cid,
    this.fallbackToLocalCover = false,
    this.failFast = false,
  });

  final String url;

  final Map<String, String>? headers;

  final String? sourceKey;

  final String? cid;

  // Use local cover if network image fails to load.
  final bool fallbackToLocalCover;

  /// 失败即报错，不做 1/2/4/8 秒退避重试。
  ///
  /// 卡片封面用 true：这些请求量大、重复（滚动/轮播会反复 resolve），
  /// 慢网下重试只会把并发槽占满；而它们都挂着占位，失败一次比转十秒好。
  final bool failFast;

  @override
  bool get enableRetry => !failFast;

  static int loadingCount = 0;

  static const _kMaxLoadingCount = 8;

  static String get _persistentCoverDir => '${App.dataPath}/cover_cache';

  static File _persistentCoverFile(String url) {
    final hash = md5.convert(utf8.encode(url)).toString();
    return File('$_persistentCoverDir/$hash.img');
  }

  static Future<void> _savePersistentCover(String url, Uint8List bytes) async {
    try {
      // AVIF/HEIC 存了也没用：Skia 解不了，下次读回来只会再失败一次。
      if (ImageDownloader.isUndecodableImageContainer(bytes)) return;
      final dir = Directory(_persistentCoverDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = _persistentCoverFile(url);
      if (!await file.exists()) {
        await file.writeAsBytes(bytes, flush: false);
      }
    } catch (_) {
      // 持久化封面缓存写入失败不影响正常展示
    }
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    while (loadingCount > _kMaxLoadingCount) {
      await Future.delayed(const Duration(milliseconds: 100));
      checkStop();
    }
    loadingCount++;
    try {
      if (url.startsWith("file://")) {
        var file = File(url.substring(7));
        return await file.readAsBytes();
      }
      // 第一层离线兜底：优先读独立持久化封面缓存（清空阅读缓存时不删除）
      if (url.isNotEmpty) {
        try {
          final persisted = _persistentCoverFile(url);
          if (await persisted.exists()) {
            final bytes = await persisted.readAsBytes();
            if (bytes.isNotEmpty) {
              // 旧版本可能存下 AVIF/HEIC：本机解不了。协商出来的才值得删掉
              // 重新下载，URL 本身就是 .avif 的删了也还是同一份字节。
              if (ImageDownloader.shouldPurgeUndecodableCache(bytes, url)) {
                try {
                  await persisted.delete();
                } catch (e) {
                  debugPrint('Failed to purge undecodable cache ${persisted.path}: $e');
                }
              } else {
                return bytes;
              }
            }
          }
        } catch (_) {
          // 路径不可用或测试环境静默回落网络
        }
      }
      await for (var progress in ImageDownloader.loadThumbnail(
        url,
        sourceKey,
        cid,
      )) {
        checkStop();
        chunkEvents.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: progress.currentBytes,
            expectedTotalBytes: progress.totalBytes,
          ),
        );
        if (progress.imageBytes != null) {
          final bytes = progress.imageBytes!;
          if (bytes.isNotEmpty && url.isNotEmpty) {
            unawaited(_savePersistentCover(url, bytes));
          }
          return bytes;
        }
      }
      throw "Error: Empty response body.";
    } catch (e) {
      if (fallbackToLocalCover && sourceKey != null && cid != null) {
        final localComic = LocalManager().find(
          cid!,
          ComicType.fromKey(sourceKey!),
        );
        if (localComic != null) {
          var file = localComic.coverFileHandle;
          if (await file.exists()) {
            var data = await file.readAsBytes();
            if (data.isNotEmpty) {
              return data;
            }
          }
        }
      }
      rethrow;
    } finally {
      loadingCount--;
    }
  }

  @override
  Future<CachedImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key => url + (sourceKey ?? "") + (cid ?? "");

  /// 与 [ImageDownloader.loadThumbnail] 的落盘 key 保持一致（用 @ 分隔）。
  /// 旧的 key 是直接拼接、没有分隔符，拿去删缓存永远删不到。
  @override
  String get cacheKey => "$url@$sourceKey${cid != null ? '@$cid' : ''}";
}
