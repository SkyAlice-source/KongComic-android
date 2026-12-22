import 'dart:async' show Future;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:kong_comic/foundation/js_engine.dart';
import 'package:kong_comic/network/images.dart';
import 'package:kong_comic/utils/image_crop.dart';
import 'package:kong_comic/utils/io.dart';
import 'base_image_provider.dart';
import 'reader_image.dart' as image_provider;
import 'package:kong_comic/foundation/appdata.dart';

class ReaderImageProvider
    extends BaseImageProvider<image_provider.ReaderImageProvider> {
  /// Image provider for normal image.
  ///
  /// [autoCropEnabled] 与 [reloadVersion] 必须在构造时快照为不可变字段：
  /// Flutter 的 `Image` / `ComicImage` / `PhotoView` 通过 `oldWidget.image != widget.image`
  /// 判断是否重新加载，且 `ImageCache` 要求 key 的 `hashCode` / `==` 在生命周期内恒定。
  /// 若在 getter 里动态读取全局设置，切换「自动裁白边」或点击重载时新旧实例会读到
  /// 同一个新值，导致 `old == new` 永远成立、当前屏图片无法刷新。
  ReaderImageProvider(
    this.imageKey,
    this.sourceKey,
    this.cid,
    this.eid,
    this.page, {
    this.enableResize = false,
    bool? autoCropEnabled,
    int? reloadVersion,
  }) : autoCropEnabled =
           autoCropEnabled ??
           (appdata.settings.getReaderSetting(
                 cid,
                 sourceKey ?? 'local',
                 'autoCropBorders',
               ) ==
               true),
       reloadVersion =
           reloadVersion ??
           (_reloadVersions["$imageKey@$sourceKey@$cid@$eid"] ?? 0);

  final String imageKey;

  final String? sourceKey;

  final String cid;

  final String eid;

  final int page;

  @override
  final bool enableResize;

  /// 构造时快照的自动裁边开关状态，确保 `key` / `==` / `hashCode` 不可变。
  final bool autoCropEnabled;

  /// 构造时快照的手动重载版本号，确保点击重载后必然触发 `didUpdateWidget`。
  final int reloadVersion;

  /// 单页手动重载版本号：点击「重新加载当前页」时递增，确保 ImageProvider.key 变化并强制重新拉取。
  ///
  /// 静态 Map 只增不减会随会话累积，超过上限时按插入顺序淘汰最久未重载的条目
  /// （被淘汰的页会退回版本 0，最多是旧缓存 key 再命中一次，无功能影响）。
  static final Map<String, int> _reloadVersions = {};
  static const int _kMaxReloadVersionEntries = 512;

  static void bumpReloadVersion(String cacheKey) {
    final next = (_reloadVersions.remove(cacheKey) ?? 0) + 1;
    _reloadVersions[cacheKey] = next; // 重新插入以刷新 LRU 顺序
    if (_reloadVersions.length > _kMaxReloadVersionEntries) {
      _reloadVersions.remove(_reloadVersions.keys.first);
    }
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    Uint8List? imageBytes;
    if (imageKey.startsWith('file://')) {
      var file = File(imageKey.substring(7));
      if (await file.exists()) {
        imageBytes = await file.readAsBytes();
      } else {
        throw "Error: File not found.";
      }
    } else {
      await for (var event in ImageDownloader.loadComicImage(
        imageKey,
        sourceKey,
        cid,
        eid,
      )) {
        checkStop();
        chunkEvents.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: event.currentBytes,
            expectedTotalBytes: event.totalBytes,
          ),
        );
        if (event.imageBytes != null) {
          imageBytes = event.imageBytes;
          break;
        }
      }
    }
    if (imageBytes == null) {
      throw "Error: Empty response body.";
    }
    if (autoCropEnabled) {
      imageBytes = await autoCropComicBorder(imageBytes);
    }
    if (appdata.settings['enableCustomImageProcessing']) {
      var script = appdata.settings['customImageProcessing'].toString();
      if (!script.contains('function processImage')) {
        return imageBytes;
      }
      var func = JsEngine().runCode('''
        (() => {
          $script
          return processImage;
        })()
      ''');
      if (func is JSInvokable) {
        var autoFreeFunc = JSAutoFreeFunction(func);
        var result = autoFreeFunc([imageBytes, cid, eid, page, sourceKey]);
        if (result is Uint8List) {
          imageBytes = result;
        } else if (result is Future) {
          var futureResult = await result;
          if (futureResult is Uint8List) {
            imageBytes = futureResult;
          }
        } else if (result is Map) {
          var image = result['image'];
          if (image is Uint8List) {
            imageBytes = image;
          } else if (image is Future) {
            JSAutoFreeFunction? onCancel;
            if (result['onCancel'] is JSInvokable) {
              onCancel = JSAutoFreeFunction(result['onCancel']);
            }
            if (onCancel == null) {
              var futureImage = await image;
              if (futureImage is Uint8List) {
                imageBytes = futureImage;
              }
            } else {
              dynamic futureImage;
              image.then((value) {
                futureImage = value;
                futureImage ??= Uint8List(0);
              });
              while (futureImage == null) {
                try {
                  checkStop();
                } catch (e) {
                  onCancel([]);
                  rethrow;
                }
                await Future.delayed(Duration(milliseconds: 50));
              }
              if (futureImage is Uint8List) {
                imageBytes = futureImage;
              }
            }
          }
        }
      }
    }
    return imageBytes!;
  }

  @override
  Future<ReaderImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key =>
      "$imageKey@$sourceKey@$cid@$eid@$enableResize@$autoCropEnabled@$reloadVersion";

  /// 落盘 key 由 [ImageDownloader.loadComicImage] 写成 4 段，不含 enableResize。
  /// 解码失败时按它删才能真正清掉损坏的缓存字节。
  @override
  String get cacheKey => "$imageKey@$sourceKey@$cid@$eid";
}
