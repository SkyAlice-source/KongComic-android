import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 自动裁剪漫画页面四周纯白/纯黑留白（在后台 Isolate 中执行，避免阻塞 UI 线程）。
///
/// 安全守卫：
/// - 四条边各自独立检测纯白（亮度 ≥ 230）或纯黑（亮度 ≤ 24）留白，
///   兼容「顶底出血、仅左右带细白边」的漫画页；
/// - 行/列非背景像素按采样点数 1%（至少 2 点）比例容错，抗长条漫噪点与小页码；
/// - 至少有一边裁掉 ≥ 2px 且剩余宽高均不少于原图 50% 时才输出裁剪结果，
///   防止误伤纯色过渡页、留白构图页或已无白边的页面。
Future<Uint8List> autoCropComicBorder(Uint8List bytes) async {
  try {
    return await Isolate.run(() => _autoCropSync(bytes));
  } catch (_) {
    return bytes;
  }
}

enum _BorderKind { none, white, black }

const int _kWhiteLumThreshold = 230;
const int _kBlackLumThreshold = 24;
const int _kMaxBorderChroma = 28;
const int _kTransparentAlphaThreshold = 16;

Uint8List _autoCropSync(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  // 多帧动图（GIF / Animated WebP）不做静态重编码，避免丢失动画帧。
  if (decoded.numFrames > 1) return bytes;
  final w = decoded.width;
  final h = decoded.height;
  if (w < 64 || h < 64) return bytes;

  final hasAlpha = decoded.hasAlpha;
  final stepX = (w ~/ 120).clamp(1, 8);
  final stepY = (h ~/ 120).clamp(1, 8);

  bool isWhiteOrTransparent(int x, int y) {
    final p = decoded.getPixel(x, y);
    if (hasAlpha && p.a <= _kTransparentAlphaThreshold) return true;
    final r = p.r.toInt();
    final g = p.g.toInt();
    final b = p.b.toInt();
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    if (maxC - minC > _kMaxBorderChroma) return false;
    final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;
    return lum >= _kWhiteLumThreshold;
  }

  bool isBlackOrTransparent(int x, int y) {
    final p = decoded.getPixel(x, y);
    if (hasAlpha && p.a <= _kTransparentAlphaThreshold) return true;
    final r = p.r.toInt();
    final g = p.g.toInt();
    final b = p.b.toInt();
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    if (maxC - minC > _kMaxBorderChroma) return false;
    final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;
    return lum <= _kBlackLumThreshold;
  }

  bool matchesKind(int x, int y, _BorderKind kind) =>
      kind == _BorderKind.white
          ? isWhiteOrTransparent(x, y)
          : isBlackOrTransparent(x, y);

  final samplesX = (w + stepX - 1) ~/ stepX;
  final maxNonBgX = math.max(2, samplesX ~/ 100);

  _BorderKind detectRowKind(int y) {
    var nonWhite = 0;
    var nonBlack = 0;
    for (var x = 0; x < w; x += stepX) {
      if (!isWhiteOrTransparent(x, y)) nonWhite++;
      if (!isBlackOrTransparent(x, y)) nonBlack++;
      if (nonWhite > maxNonBgX && nonBlack > maxNonBgX) {
        return _BorderKind.none;
      }
    }
    if (nonWhite <= maxNonBgX) return _BorderKind.white;
    if (nonBlack <= maxNonBgX) return _BorderKind.black;
    return _BorderKind.none;
  }

  bool isRowBorder(int y, _BorderKind kind) {
    var nonBg = 0;
    for (var x = 0; x < w; x += stepX) {
      if (!matchesKind(x, y, kind)) {
        nonBg++;
        if (nonBg > maxNonBgX) return false;
      }
    }
    return true;
  }

  // 最外侧偶有 1px 扫描黑线/拼接伪影：若第 0 行未命中，再试探第 1 行。
  var top = 0;
  var topKind = detectRowKind(0);
  if (topKind == _BorderKind.none) {
    topKind = detectRowKind(1);
    if (topKind != _BorderKind.none) top = 1;
  }
  if (topKind != _BorderKind.none) {
    final maxTop = h ~/ 3;
    while (top < maxTop && isRowBorder(top, topKind)) {
      top++;
    }
  }

  var bottom = h - 1;
  var bottomKind = detectRowKind(h - 1);
  if (bottomKind == _BorderKind.none) {
    bottomKind = detectRowKind(h - 2);
    if (bottomKind != _BorderKind.none) bottom = h - 2;
  }
  if (bottomKind != _BorderKind.none) {
    final minBottom = h * 2 ~/ 3;
    while (bottom > minBottom && isRowBorder(bottom, bottomKind)) {
      bottom--;
    }
  }
  if (bottom <= top) return bytes;

  final spanH = bottom - top + 1;
  final samplesY = (spanH + stepY - 1) ~/ stepY;
  final maxNonBgY = math.max(2, samplesY ~/ 100);

  _BorderKind detectColKind(int x) {
    var nonWhite = 0;
    var nonBlack = 0;
    for (var y = top; y <= bottom; y += stepY) {
      if (!isWhiteOrTransparent(x, y)) nonWhite++;
      if (!isBlackOrTransparent(x, y)) nonBlack++;
      if (nonWhite > maxNonBgY && nonBlack > maxNonBgY) {
        return _BorderKind.none;
      }
    }
    if (nonWhite <= maxNonBgY) return _BorderKind.white;
    if (nonBlack <= maxNonBgY) return _BorderKind.black;
    return _BorderKind.none;
  }

  bool isColBorder(int x, _BorderKind kind) {
    var nonBg = 0;
    for (var y = top; y <= bottom; y += stepY) {
      if (!matchesKind(x, y, kind)) {
        nonBg++;
        if (nonBg > maxNonBgY) return false;
      }
    }
    return true;
  }

  var left = 0;
  var leftKind = detectColKind(0);
  if (leftKind == _BorderKind.none) {
    leftKind = detectColKind(1);
    if (leftKind != _BorderKind.none) left = 1;
  }
  if (leftKind != _BorderKind.none) {
    final maxLeft = w ~/ 3;
    while (left < maxLeft && isColBorder(left, leftKind)) {
      left++;
    }
  }

  var right = w - 1;
  var rightKind = detectColKind(w - 1);
  if (rightKind == _BorderKind.none) {
    rightKind = detectColKind(w - 2);
    if (rightKind != _BorderKind.none) right = w - 2;
  }
  if (rightKind != _BorderKind.none) {
    final minRight = w * 2 ~/ 3;
    while (right > minRight && isColBorder(right, rightKind)) {
      right--;
    }
  }
  if (right <= left) return bytes;

  final cropW = right - left + 1;
  final cropH = bottom - top + 1;
  final maxTrimmed = math.max(
    math.max(top, (h - 1) - bottom),
    math.max(left, (w - 1) - right),
  );
  if (maxTrimmed < 2 || cropW < w * 0.5 || cropH < h * 0.5) {
    return bytes;
  }

  final cropped = img.copyCrop(
    decoded,
    x: left,
    y: top,
    width: cropW,
    height: cropH,
  );
  // 若裁剪结果仍含透明/半透明像素，用 PNG 保留 Alpha 通道，避免 JPG 编码把透明区变黑底。
  if (hasAlpha && _hasTransparentPixel(cropped)) {
    return Uint8List.fromList(img.encodePng(cropped));
  }
  return Uint8List.fromList(img.encodeJpg(cropped, quality: 92));
}

bool _hasTransparentPixel(img.Image image) {
  final stepX = (image.width ~/ 64).clamp(1, 8);
  final stepY = (image.height ~/ 64).clamp(1, 8);
  for (var y = 0; y < image.height; y += stepY) {
    for (var x = 0; x < image.width; x += stepX) {
      if (image.getPixel(x, y).a < 250) {
        return true;
      }
    }
  }
  return false;
}
