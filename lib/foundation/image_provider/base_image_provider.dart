import 'dart:async' show Future, StreamController, scheduleMicrotask;
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui show Codec, FrameInfo;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:kong_comic/foundation/cache_manager.dart';
import 'package:kong_comic/foundation/log.dart';

abstract class BaseImageProvider<T extends BaseImageProvider<T>>
    extends ImageProvider<T> {
  const BaseImageProvider();

  static const int maxImagePixel = 2560 * 1440;
  static const int _maxTextureDim = 8192;

  static TargetImageSize _getTargetSize(
    int width,
    int height, {
    int maxPixels = maxImagePixel,
    bool preserveLongStrip = true,
  }) {
    // ignore invalid size
    if (width <= 0 || height <= 0) {
      return TargetImageSize(width: width, height: height);
    }
    // 超宽/超长条漫不做总像素压缩（阅读器内页需要清晰度），但必须夹在安全 GPU
    // 纹理上限内；封面缩略图（preserveLongStrip == false）则始终按卡片像素上限
    // 降采样，避免 1200×6000 条漫首图当封面时吃掉 28MB RGBA 显存。
    final imageRatio = width / height;
    if (preserveLongStrip && (imageRatio > 2 || imageRatio < 0.5)) {
      if (width > _maxTextureDim || height > _maxTextureDim) {
        final scale = min(_maxTextureDim / width, _maxTextureDim / height);
        return TargetImageSize(
          width: (width * scale).round().clamp(1, _maxTextureDim),
          height: (height * scale).round().clamp(1, _maxTextureDim),
        );
      }
      return TargetImageSize(width: width, height: height);
    }
    // resize if too large
    if (width * height > maxPixels) {
      final ratio = sqrt(maxPixels / (width * height));
      return TargetImageSize(
        width: (width * ratio).round().clamp(1, _maxTextureDim),
        height: (height * ratio).round().clamp(1, _maxTextureDim),
      );
    }
    return TargetImageSize(width: width, height: height);
  }

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _loadBufferAsync(key, chunkEvents, decode),
      chunkEvents: chunkEvents.stream,
      scale: 1.0,
      informationCollector: () sync* {
        yield DiagnosticsProperty<ImageProvider>(
          'Image provider: $this \n Image key: $key',
          this,
          style: DiagnosticsTreeStyle.errorProperty,
        );
      },
    );
  }

  Future<ui.Codec> _loadBufferAsync(
    T key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    try {
      int retryTime = 1;

      bool stop = false;

      chunkEvents.onCancel = () {
        stop = true;
      };

      Uint8List? data;

      while (data == null && !stop) {
        try {
          data = await load(chunkEvents, () {
            if (stop) {
              throw const _ImageLoadingStopException();
            }
          });
        } on _ImageLoadingStopException {
          rethrow;
        } catch (e) {
          // 封面类请求（卡片缩略图）不重试：断网时退避 1+2+4+8 秒才报错，
          // 期间占着 8 个并发槽，用户看到的就是「一直转、一直白」。
          if (!enableRetry) rethrow;
          if (e.toString().contains("Invalid Status Code: 404")) {
            rethrow;
          }
          if (e.toString().contains("Invalid Status Code: 403")) {
            rethrow;
          }
          if (e.toString().contains("handshake")) {
            if (retryTime < 5) {
              retryTime = 5;
            }
          }
          retryTime <<= 1;
          if (retryTime > (1 << 3) || stop) {
            rethrow;
          }
          await Future.delayed(Duration(seconds: retryTime));
        }
      }

      if (stop) {
        throw const _ImageLoadingStopException();
      }

      if (data!.isEmpty) {
        throw Exception("Empty image data");
      }

      Future<ui.Codec> decodeWithBuffer(
        Uint8List bytes, {
        required bool useResize,
      }) async {
        // 千万不要在这里 dispose buffer！
        // dart:ui 的 instantiateImageCodecWithSize 内部已经有
        // `finally { buffer.dispose(); }`（sky_engine/lib/ui/painting.dart）。
        // 我们再 dispose 一次会命中 ImmutableBuffer.dispose 里的
        // `assert(!_debugDisposed)`：
        //   · debug 包：直接抛 assertion，被外层 catch 吞掉 → 所有图片都变成
        //     「Could not decompress image」（封面全显示重试）；
        //   · release 包：assert 不生效，变成重复释放原生内存。
        final buffer = await ImmutableBuffer.fromUint8List(bytes);
        return decode(
          buffer,
          getTargetSize: useResize
              ? (w, h) => _getTargetSize(
                    w,
                    h,
                    maxPixels: targetMaxPixel,
                    preserveLongStrip: preserveLongStrip,
                  )
              : null,
        );
      }

      Future<ui.Codec> decodeFallbackChain({bool pixelFailure = false}) async {
        final rawData = data!;
        // 兜底 1 只对「decode() 自己抛错」有意义（带 getTargetSize 的缩放解码
        // 路径对少数 WebP/交错 PNG 会失败）。
        //
        // pixelFailure = true 表示 Skia 已经**解析成功但解不出像素**（AVIF/HEIC、
        // CMYK 等）。这种失败换同一套 Skia 参数重试毫无意义 —— 而且会立刻
        // 「成功」返回一个下一次 getNextFrame 仍然抛错的 codec，把真正有效的
        // 平台转码兜底整个跳过（这正是章节 AVIF 图一直解不出来的原因）。
        if (!pixelFailure && enableResize) {
          try {
            return await decodeWithBuffer(rawData, useResize: false);
          } catch (e) {
            debugPrint('Unresized image decode fallback failed: $e');
          }
        }

        // 兜底 2：Skia 解码/解压失败（含 Could not decompress image、AVIF、
        // HEIC/HEIF、CMYK/容错 JPEG、超大条漫等）时，交给 Android 平台
        // ImageDecoder (API 28+) / BitmapFactory 转码为标准 JPEG/PNG。
        if (!_looksLikeTextError(rawData)) {
          final converted = await tryPlatformDecodeFallback(rawData);
          if (converted != null) {
            try {
              final codec = await decodeWithBuffer(
                converted,
                useResize: enableResize,
              );
              // 转码产物一定是我们自己压出来的 JPEG/PNG，真正解一次确认能用，
              // 免得又把「解不出像素的 codec」交给渲染层。
              await codec.getNextFrame();
              try {
                await CacheManager().writeCache(cacheKey, converted);
              } catch (e) {
                debugPrint('Failed to persist platform-decoded cache $cacheKey: $e');
              }
              return codec;
            } catch (_) {
              // 兜底字节仍解不了，继续走错误处理。
            }
          }
        }

        await CacheManager().delete(cacheKey);
        scheduleMicrotask(() {
          PaintingBinding.instance.imageCache.evict(key);
        });
        if (_looksLikeTextError(rawData)) {
          final preview = const Utf8Decoder(allowMalformed: true)
              .convert(rawData.sublist(0, min(rawData.length, 240)))
              .trim();
          throw Exception("Expected image data, but got text: $preview");
        }
        throw Exception("Could not decompress image");
      }

      // 若明显是 HTML/JSON 错误响应（如 CDN 403/502/Cloudflare 网页），直接报错，
      // 避免送进解码器后抛出误导性的 Could not decompress image。
      if (_looksLikeTextError(data)) {
        await CacheManager().delete(cacheKey);
        final preview = const Utf8Decoder(allowMalformed: true)
            .convert(data.sublist(0, min(data.length, 240)))
            .trim();
        throw Exception("Expected image data, but got text: $preview");
      }

      try {
        final primaryCodec = await decodeWithBuffer(
          data,
          useResize: enableResize,
        );
        // 关键：Skia 常常在 decode()（仅解析文件头）成功，直到渲染层调
        // codec.getNextFrame() 解压像素时才抛「Could not decompress image」。
        // 用 _FallbackCodec 拦截 getNextFrame() 失败并自动转入原生转码兜底。
        return _FallbackCodec(
          primary: primaryCodec,
          // 走到这里说明 Skia 解不出像素，直接要平台转码，别再让 Skia 重试。
          onDecompressFailed: () =>
              decodeFallbackChain(pixelFailure: true),
        );
      } catch (e) {
        debugPrint('Primary image decode failed, trying fallbacks: $e');
        return await decodeFallbackChain();
      }
    } on _ImageLoadingStopException {
      rethrow;
    } catch (e, s) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      Log.error("Image Loading", e, s);
      rethrow;
    } finally {
      chunkEvents.close();
    }
  }

  /// 已知图片格式的文件头（JPEG/PNG/GIF/BMP/RIFF-WebP/ISO-BMFF）。
  static bool _hasKnownImageMagic(Uint8List d) {
    bool at(int offset, List<int> sig) {
      if (d.length < offset + sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (d[offset + i] != sig[i]) return false;
      }
      return true;
    }

    return at(0, const [0xFF, 0xD8, 0xFF]) || // JPEG
        at(0, const [0x89, 0x50, 0x4E, 0x47]) || // PNG
        at(0, const [0x47, 0x49, 0x46, 0x38]) || // GIF8
        at(0, const [0x42, 0x4D]) || // BMP
        at(0, const [0x52, 0x49, 0x46, 0x46]) || // RIFF (WebP)
        at(4, const [0x66, 0x74, 0x79, 0x70]); // 'ftyp' (AVIF/HEIC)
  }

  /// 判断字节是否明显是文本 / HTML / XML / JSON 错误页（例如 CDN 返回的 403/502/CF 页），
  /// 避免把错误网页送进原生解码器并报成误导性的图片解码失败。
  static bool _looksLikeTextError(Uint8List data) {
    if (data.isEmpty) return true;
    // 先看魔数：已知图片格式直接判否。否则下面「<2KB 且是合法 UTF-8 就当文本」
    // 那条规则会误伤极小的合法图片（如几十字节的 1x1 GIF/PNG）。
    if (_hasKnownImageMagic(data)) return false;
    var offset = 0;
    // 跳过 UTF-8 BOM
    if (data.length >= 3 &&
        data[0] == 0xEF &&
        data[1] == 0xBB &&
        data[2] == 0xBF) {
      offset = 3;
    }
    // 跳过前导空白
    while (offset < data.length &&
        offset < 64 &&
        (data[offset] == 0x20 ||
            data[offset] == 0x09 ||
            data[offset] == 0x0A ||
            data[offset] == 0x0D)) {
      offset++;
    }
    if (offset < data.length) {
      final headLen = min(data.length - offset, 32);
      final head = String.fromCharCodes(
        data.sublist(offset, offset + headLen),
      ).toLowerCase();
      if (head.startsWith('<!doctype') ||
          head.startsWith('<html') ||
          head.startsWith('<?xml') ||
          head.startsWith('<head') ||
          head.startsWith('<body') ||
          head.startsWith('{"')) {
        return true;
      }
    }
    if (data.length >= 2 * 1024) return false;
    try {
      const Utf8Codec(allowMalformed: false).decoder.convert(data);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 通过 Android 平台 ImageDecoder (API 28+) / BitmapFactory 将 Skia 解不了的
  /// 图片（AVIF、HEIF/HEIC、CMYK/容错 JPEG、超大条漫等）转为标准 JPEG/PNG。
  static const MethodChannel _platformDecodeChannel = MethodChannel(
    'kong_comic/method_channel',
  );

  static Future<Uint8List?> tryPlatformDecodeFallback(Uint8List data) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final result = await _platformDecodeChannel.invokeMethod<Uint8List>(
          'decodeAvif',
          data,
        );
        if (result != null && result.isNotEmpty) return result;
      } on PlatformException catch (e) {
        debugPrint('Platform image decode fallback failed: ${e.message}');
      } catch (e) {
        // 例如 MissingPluginException（旧包未重新编译原生侧）：
        // 以前这里 `catch (_) {}` 会把原因吞掉，排查时只看得到
        // 「Could not decompress image」，完全不知道兜底压根没跑起来。
        debugPrint('Platform image decode fallback unavailable: $e');
      }
    }
    return null;
  }

  Future<Uint8List> load(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
  );

  String get key;

  /// 磁盘缓存的 key —— 解码失败时要删的那条记录用的键。
  ///
  /// 默认与 [key] 相同；用 [ImageDownloader] 落盘的子类必须覆写成**写下时的
  /// 那个 key**，否则删除是空操作（见 load 里的注释）。
  String get cacheKey => key;

  @override
  bool operator ==(Object other) {
    return other is BaseImageProvider<T> && key == other.key;
  }

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() {
    return "$runtimeType($key)";
  }

  bool get enableResize => false;

  /// 开启 [enableResize] 时的最大解码像素数（默认 2560×1440，封面缩略图子类可覆写压小）。
  int get targetMaxPixel => maxImagePixel;

  /// 是否保留超长条漫的总像素不压缩（内页为 true，卡片封面缩略图覆写为 false）。
  bool get preserveLongStrip => true;

  /// 失败后是否按 1/2/4/8 秒退避重试。见 [CachedImageProvider.failFast]。
  bool get enableRetry => true;
}

typedef FileDecoderCallback = Future<ui.Codec> Function(Uint8List);

class _ImageLoadingStopException implements Exception {
  const _ImageLoadingStopException();
}

/// 包装 [ui.Codec]，在 [getNextFrame] 真正解压像素抛出
/// `Could not decompress image` 时自动切换至原生兜底解码器，正常图片零开销。
class _FallbackCodec implements ui.Codec {
  _FallbackCodec({
    required ui.Codec primary,
    required Future<ui.Codec> Function() onDecompressFailed,
  }) : _active = primary,
       _onDecompressFailed = onDecompressFailed;

  ui.Codec _active;
  Future<ui.Codec> Function()? _onDecompressFailed;
  bool _fallbackAttempted = false;

  @override
  int get frameCount => _active.frameCount;

  @override
  int get repetitionCount => _active.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    try {
      return await _active.getNextFrame();
    } catch (_) {
      if (_fallbackAttempted || _onDecompressFailed == null) rethrow;
      _fallbackAttempted = true;
      final fallbackFn = _onDecompressFailed!;
      _onDecompressFailed = null;
      final next = await fallbackFn();
      _active.dispose();
      _active = next;
      return await _active.getNextFrame();
    }
  }

  @override
  void dispose() {
    _onDecompressFailed = null;
    _active.dispose();
  }
}
