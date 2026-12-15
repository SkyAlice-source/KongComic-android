import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 自动裁剪漫画页面四周纯白/纯黑留白（在后台 Isolate 中执行，避免阻塞 UI 线程）。
///
/// 安全守卫：
/// - 仅当四角采样均值接近纯白（亮度 ≥ 235）或纯黑（亮度 ≤ 20）时才尝试裁剪；
/// - 裁剪后若剩余宽高不足原图 50%，或四边总裁剪量不足 2%，直接返回原图字节，
///   防止误伤纯色过渡页、留白构图页或已无白边的页面。
Future<Uint8List> autoCropComicBorder(Uint8List bytes) async {
  try {
    return await Isolate.run(() => _autoCropSync(bytes));
  } catch (_) {
    return bytes;
  }
}

Uint8List _autoCropSync(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  final w = decoded.width;
  final h = decoded.height;
  if (w < 64 || h < 64) return bytes;

  // 采样四角判断背景是否为纯白或纯黑留白
  final corners = [
    decoded.getPixel(2, 2),
    decoded.getPixel(w - 3, 2),
    decoded.getPixel(2, h - 3),
    decoded.getPixel(w - 3, h - 3),
  ];
  var sumLum = 0;
  for (final p in corners) {
    sumLum += ((p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000);
  }
  final avgLum = sumLum ~/ 4;
  final bool isWhiteBg = avgLum >= 235;
  final bool isBlackBg = avgLum <= 20;
  if (!isWhiteBg && !isBlackBg) return bytes;

  bool isBgPixel(int x, int y) {
    final p = decoded.getPixel(x, y);
    final lum = (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;
    return isWhiteBg ? lum >= 232 : lum <= 24;
  }

  final stepX = (w ~/ 120).clamp(1, 8);
  final stepY = (h ~/ 120).clamp(1, 8);

  bool isRowBg(int y) {
    var nonBg = 0;
    for (var x = 0; x < w; x += stepX) {
      if (!isBgPixel(x, y)) {
        nonBg++;
        if (nonBg > 2) return false;
      }
    }
    return true;
  }

  bool isColBg(int x, int top, int bottom) {
    var nonBg = 0;
    for (var y = top; y <= bottom; y += stepY) {
      if (!isBgPixel(x, y)) {
        nonBg++;
        if (nonBg > 2) return false;
      }
    }
    return true;
  }

  var top = 0;
  while (top < h ~/ 3 && isRowBg(top)) {
    top += 2;
  }
  var bottom = h - 1;
  while (bottom > h * 2 ~/ 3 && isRowBg(bottom)) {
    bottom -= 2;
  }
  if (bottom <= top) return bytes;

  var left = 0;
  while (left < w ~/ 3 && isColBg(left, top, bottom)) {
    left += 2;
  }
  var right = w - 1;
  while (right > w * 2 ~/ 3 && isColBg(right, top, bottom)) {
    right -= 2;
  }
  if (right <= left) return bytes;

  // 留 4px 呼吸边，避免紧贴漫画分镜框线
  top = (top - 4).clamp(0, h - 1);
  bottom = (bottom + 4).clamp(top + 1, h - 1);
  left = (left - 4).clamp(0, w - 1);
  right = (right + 4).clamp(left + 1, w - 1);

  final cropW = right - left + 1;
  final cropH = bottom - top + 1;
  final trimmedRatio = 1.0 - (cropW * cropH) / (w * h);
  if (trimmedRatio < 0.03 || cropW < w * 0.5 || cropH < h * 0.5) {
    return bytes;
  }

  final cropped = img.copyCrop(
    decoded,
    x: left,
    y: top,
    width: cropW,
    height: cropH,
  );
  return Uint8List.fromList(img.encodeJpg(cropped, quality: 92));
}
