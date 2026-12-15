import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:kong_comic/foundation/cache_manager.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/consts.dart';
import 'package:kong_comic/utils/image.dart';

import 'app_dio.dart';

abstract class ImageDownloader {
  /// Flutter 引擎（Skia）内置的解码器只有 JPEG / PNG / GIF / WebP / BMP，
  /// **完全没有 AVIF / HEIC**。但漫画源脚本普遍在请求头里写着
  /// `Accept: image/avif,image/webp,image/*,*/*;q=0.8`，支持内容协商的 CDN
  /// （包子漫画 static-tw、哔哩漫画等）就会返回 AVIF —— 客户端 100% 解不出来，
  /// 表现为封面全是「重试」、章节图报 Could not decompress image。
  ///
  /// 设备端 ImageDecoder 兜底也不是所有机型都带 AV1 解码器（实测华为 MRX-W09、
  /// MuMu 模拟器都返回 null），所以不能只靠兜底。
  ///
  /// 唯一在全部设备上都成立的做法：发请求前把 avif / heic 从 Accept 里摘掉，
  /// 让服务端退回 WebP / JPEG。`image/*` 已经覆盖 webp+jpeg，语义不变。
  static Map<String, dynamic> stripUndecodableAccept(Object? headers) {
    final result = <String, dynamic>{};
    if (headers is Map) {
      headers.forEach((k, v) => result[k.toString()] = v);
    }
    for (final key in result.keys.toList()) {
      if (key.toLowerCase() != 'accept') continue;
      final value = result[key];
      if (value is! String) continue;
      final lowered = value.toLowerCase();
      if (!lowered.contains('avif') && !lowered.contains('heic')) continue;
      final kept = value
          .split(',')
          .where((part) {
            final p = part.toLowerCase();
            return !p.contains('avif') && !p.contains('heic');
          })
          .join(',');
      result[key] = kept.trim().isEmpty ? '*/*' : kept;
    }
    return result;
  }

  /// 缓存里这份字节该不该丢掉重下？
  ///
  /// 只在「格式是协商出来的」时才值得重下：地址本身是 `xxx.jpg?w=285`，服务端
  /// 按 Accept 给了 AVIF —— 换掉 Accept 再要一次就能拿到 JPEG。
  ///
  /// 地址本身就以 `.avif` 结尾的（包子源章节图大量如此）重下还是 AVIF，丢掉
  /// 缓存只会变成「每翻一次页就重新下载一遍」，比命中缓存解不出来更糟。
  static bool shouldPurgeUndecodableCache(List<int> data, String url) {
    if (!isUndecodableImageContainer(data)) return false;
    final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
    return !path.endsWith('.avif') &&
        !path.endsWith('.heic') &&
        !path.endsWith('.heif');
  }

  /// 判断字节是不是本机解不了的 ISO-BMFF 容器（AVIF / HEIC / HEIF）。
  ///
  /// 缓存里可能残留旧版本用 `Accept: image/avif` 拉下来的 AVIF 字节：它们
  /// 永远解码失败，而「重试」只会把同一份坏字节再读一遍。命中就丢掉重下。
  static bool isUndecodableImageContainer(List<int> data) {
    if (data.length < 12) return false;
    // ISO-BMFF: [4 字节 box size] 'f' 't' 'y' 'p' [4 字节 major brand]
    if (data[4] != 0x66 ||
        data[5] != 0x74 ||
        data[6] != 0x79 ||
        data[7] != 0x70) {
      return false;
    }
    final brand = String.fromCharCodes(data.sublist(8, 12)).toLowerCase();
    return brand == 'avif' ||
        brand == 'avis' ||
        brand == 'heic' ||
        brand == 'heix' ||
        brand == 'heim' ||
        brand == 'heis' ||
        brand == 'hevc' ||
        brand == 'hevx' ||
        brand == 'mif1' ||
        brand == 'msf1';
  }
  static Stream<ImageDownloadProgress> loadThumbnail(
    String url,
    String? sourceKey, [
    String? cid,
  ]) async* {
    // Guard against empty/invalid URLs: the upstream `configs['url'] ?? url`
    // fallback would otherwise hand dio an empty string and fail with
    // "No host specified in URI".
    var effectiveUrl = url;
    if (effectiveUrl.isEmpty) {
      throw "Error: Empty image URL.";
    }
    final cacheKey = "$effectiveUrl@$sourceKey${cid != null ? '@$cid' : ''}";
    final cache = await CacheManager().findCache(cacheKey);

    if (cache != null) {
      var data = await cache.readAsBytes();
      // 旧缓存可能是 AVIF/HEIC（旧版 Accept 头协商出来的），本机解不了。
      // 如果是「协商出来的」就删掉重下；URL 本身就是 .avif 的保留缓存，
      // 重下也是同一份字节，只会白耗流量。
      if (!shouldPurgeUndecodableCache(data, effectiveUrl)) {
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
        );
        return;
      }
      await CacheManager().delete(cacheKey);
    }

    var configs = <String, dynamic>{};
    if (sourceKey != null) {
      var comicSource = ComicSource.find(sourceKey);
      configs =
          comicSource?.getThumbnailLoadingConfig?.call(effectiveUrl) ?? {};
    }
    configs['headers'] ??= {};
    if (configs['headers']['user-agent'] == null &&
        configs['headers']['User-Agent'] == null) {
      configs['headers']['user-agent'] = webUA;
    }

    if (((configs['url'] as String?) ?? effectiveUrl).startsWith('cover.') &&
        sourceKey != null) {
      var comicSource = ComicSource.find(sourceKey);
      if (comicSource != null) {
        var comicInfo = await comicSource.loadComicInfo!(cid!);
        yield* loadThumbnail(comicInfo.data.cover, sourceKey);
        return;
      }
    }

    var dio = AppDio(
      BaseOptions(
        headers: stripUndecodableAccept(configs['headers']),
        method: configs['method'] ?? 'GET',
        responseType: ResponseType.stream,
      ),
    );

    String requestUrl = configs['url'] ?? effectiveUrl;
    if (requestUrl.isEmpty) {
      throw "Error: Empty image URL.";
    }
    if (requestUrl.startsWith('//')) {
      requestUrl = 'https:$requestUrl';
    }
    var req = await dio.request<ResponseBody>(
      requestUrl,
      data: configs['data'],
    );
    var stream = req.data?.stream ?? (throw "Error: Empty response body.");
    int? expectedBytes = req.data!.contentLength;
    if (expectedBytes == -1) {
      expectedBytes = null;
    }
    var bytesBuilder = BytesBuilder();
    await for (var data in stream) {
      bytesBuilder.add(data);
      if (expectedBytes != null) {
        yield ImageDownloadProgress(
          currentBytes: bytesBuilder.length,
          totalBytes: expectedBytes,
        );
      }
    }

    List<int> buffer = bytesBuilder.takeBytes();

    if (configs['onResponse'] is JSInvokable) {
      buffer = (configs['onResponse'] as JSInvokable)([
        Uint8List.fromList(buffer),
      ]);
      (configs['onResponse'] as JSInvokable).free();
    }

    await CacheManager().writeCache(cacheKey, buffer);
    yield ImageDownloadProgress(
      currentBytes: buffer.length,
      totalBytes: buffer.length,
      imageBytes: buffer is Uint8List ? buffer : Uint8List.fromList(buffer),
    );
  }

  static final _loadingImages =
      <String, _StreamWrapper<ImageDownloadProgress>>{};

  /// Cancel all loading images.
  static void cancelAllLoadingImages() {
    for (var wrapper in _loadingImages.values) {
      wrapper.cancel();
    }
    _loadingImages.clear();
  }

  /// Load a comic image from the network or cache.
  /// The function will prevent multiple requests for the same image.
  static Stream<ImageDownloadProgress> loadComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) {
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    if (_loadingImages.containsKey(cacheKey)) {
      return _loadingImages[cacheKey]!.stream;
    }
    final cancelToken = CancelToken();
    final stream = _StreamWrapper<ImageDownloadProgress>(
      _loadComicImage(imageKey, sourceKey, cid, eid, cancelToken),
      (wrapper) {
        _loadingImages.remove(cacheKey);
      },
      cancelToken: cancelToken,
    );
    _loadingImages[cacheKey] = stream;
    return stream.stream;
  }

  static Stream<ImageDownloadProgress> loadComicImageUnwrapped(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) {
    return _loadComicImage(imageKey, sourceKey, cid, eid, null);
  }

  static Stream<ImageDownloadProgress> _loadComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid, [
    CancelToken? cancelToken,
  ]) async* {
    // Guard against empty/invalid image keys (defensive: same as loadThumbnail).
    if (imageKey.isEmpty) {
      throw "Error: Empty image URL.";
    }
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    final cache = await CacheManager().findCache(cacheKey);

    if (cache != null) {
      var data = await cache.readAsBytes();
      // 旧缓存可能是 AVIF/HEIC（旧版 Accept 头协商出来的），本机解不了。
      // 留着只会让「重试」反复读到同一份坏字节，直接删掉走网络重下。
      if (!shouldPurgeUndecodableCache(data, imageKey)) {
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
        );
        return;
      }
      await CacheManager().delete(cacheKey);
    }

    Future<Map<String, dynamic>?> Function()? onLoadFailed;

    var configs = <String, dynamic>{};
    if (sourceKey != null) {
      // sourceKey 非空不代表源还在：源被停用/卸载后 find 返回 null，
      // 这里空断言会让整张图加载直接崩溃，降级为空配置（用默认 UA）。
      var comicSource = ComicSource.find(sourceKey);
      configs =
          (await comicSource?.getImageLoadingConfig?.call(
            imageKey,
            cid,
            eid,
          )) ??
          {};
    }
    var retryLimit = 5;
    while (true) {
      try {
        configs['headers'] ??= {'user-agent': webUA};

        if (configs['onLoadFailed'] is JSInvokable) {
          onLoadFailed = () async {
            dynamic result = (configs['onLoadFailed'] as JSInvokable)([]);
            if (result is Future) {
              result = await result;
            }
            if (result is! Map<String, dynamic>) return null;
            return result;
          };
        }

        var dio = AppDio(
          BaseOptions(
            headers: stripUndecodableAccept(configs['headers']),
            method: configs['method'] ?? 'GET',
            responseType: ResponseType.stream,
          ),
        );

        var req = await dio.request<ResponseBody>(
          configs['url'] ?? imageKey,
          data: configs['data'],
          cancelToken: cancelToken,
        );
        var stream = req.data?.stream ?? (throw "Error: Empty response body.");
        int? expectedBytes = req.data!.contentLength;
        if (expectedBytes == -1) {
          expectedBytes = null;
        }
        var bytesBuilder = BytesBuilder();
        await for (var data in stream) {
          bytesBuilder.add(data);
          yield ImageDownloadProgress(
            currentBytes: bytesBuilder.length,
            totalBytes: expectedBytes,
          );
        }

        List<int> buffer;
        if (configs['onResponse'] is JSInvokable) {
          dynamic result = (configs['onResponse'] as JSInvokable)([
            bytesBuilder.takeBytes(),
          ]);
          if (result is Future) {
            result = await result;
          }
          if (result is List<int>) {
            buffer = result;
          } else {
            throw "Error: Invalid onResponse result.";
          }
          (configs['onResponse'] as JSInvokable).free();
        } else {
          buffer = bytesBuilder.takeBytes();
        }

        Uint8List data;
        if (buffer is Uint8List) {
          data = buffer;
        } else {
          data = Uint8List.fromList(buffer);
          buffer.clear();
        }

        if (configs['modifyImage'] != null) {
          var newData = await modifyImageWithScript(
            data,
            configs['modifyImage'],
          );
          data = newData;
        }

        await CacheManager().writeCache(cacheKey, data);
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
        );
        return;
      } catch (e) {
        if (retryLimit < 0 || onLoadFailed == null) {
          rethrow;
        }
        // 源站返回 429 限流时不能 0ms 连续重打（否则几百毫秒内打满限流直接报错）：
        // 优先尊重 Retry-After，否则做 1.5s 起步的温和退避。
        if (e is DioException && e.response?.statusCode == 429) {
          final retryAfter = int.tryParse(
            e.response?.headers.value('retry-after') ?? '',
          );
          final waitMs = retryAfter != null
              ? (retryAfter.clamp(1, 15) * 1000)
              : (1500 * (6 - retryLimit)).clamp(1500, 6000);
          await Future<void>.delayed(Duration(milliseconds: waitMs));
          if (cancelToken?.isCancelled ?? false) {
            rethrow;
          }
        }
        var newConfig = await onLoadFailed();
        (configs['onLoadFailed'] as JSInvokable).free();
        onLoadFailed = null;
        if (newConfig == null) {
          rethrow;
        }
        configs = newConfig;
        retryLimit--;
      } finally {
        if (onLoadFailed != null) {
          (configs['onLoadFailed'] as JSInvokable).free();
        }
      }
    }
  }
}

/// A wrapper class for a stream that
/// allows multiple listeners to listen to the same stream.
class _StreamWrapper<T> {
  final Stream<T> _stream;

  final List<StreamController> controllers = [];

  final void Function(_StreamWrapper<T> wrapper) onClosed;

  final CancelToken? cancelToken;

  bool isClosed = false;

  _StreamWrapper(this._stream, this.onClosed, {this.cancelToken}) {
    _listen();
  }

  void _listen() async {
    try {
      await for (var data in _stream) {
        if (isClosed) {
          break;
        }
        // Iterate over a copy to avoid ConcurrentModificationError
        // when listeners cancel during callback execution.
        for (var controller in controllers.toList()) {
          if (!controller.isClosed) {
            controller.add(data);
          }
        }
        // If all listeners have cancelled, stop consuming the upstream stream.
        if (controllers.isEmpty) {
          break;
        }
      }
    } catch (e) {
      for (var controller in controllers.toList()) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      }
    } finally {
      for (var controller in controllers.toList()) {
        if (!controller.isClosed) {
          controller.close();
        }
      }
      controllers.clear();
      isClosed = true;
      onClosed(this);
    }
  }

  Stream<T> get stream {
    if (isClosed) {
      throw Exception('Stream is closed');
    }
    var controller = StreamController<T>();
    controllers.add(controller);
    controller.onCancel = () {
      controllers.remove(controller);
    };
    return controller.stream;
  }

  void cancel() {
    cancelToken?.cancel();
    for (var controller in controllers.toList()) {
      controller.close();
    }
    controllers.clear();
    isClosed = true;
  }
}

class ImageDownloadProgress {
  final int currentBytes;

  final int? totalBytes;

  final Uint8List? imageBytes;

  const ImageDownloadProgress({
    required this.currentBytes,
    required this.totalBytes,
    this.imageBytes,
  });
}
