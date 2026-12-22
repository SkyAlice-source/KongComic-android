import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/image_provider/reader_image.dart';
import 'package:kong_comic/utils/image_crop.dart';

void main() {
  group('自动裁白边（autoCropComicBorder）', () {
    test('带明显白边的漫画页会被裁掉白边且保留主体内容', () async {
      final canvas = img.Image(width: 200, height: 300);
      img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
      // 中央绘制 120×180 的深色漫画内容区
      img.fillRect(
        canvas,
        x1: 40,
        y1: 60,
        x2: 159,
        y2: 239,
        color: img.ColorRgb8(30, 30, 30),
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, lessThan(160));
      expect(decoded.width, greaterThanOrEqualTo(120));
      expect(decoded.height, lessThan(240));
      expect(decoded.height, greaterThanOrEqualTo(180));
    });

    test('纯白过渡页不会被误裁成极小图，安全返回原图', () async {
      final blank = img.Image(width: 200, height: 300);
      img.fill(blank, color: img.ColorRgb8(255, 255, 255));
      final input = Uint8List.fromList(img.encodePng(blank));

      final output = await autoCropComicBorder(input);
      expect(output, equals(input));
    });

    test('仅左右 1% 细白边也能精准裁干净（不再被 3% 门槛或 4px 留白放过）', () async {
      // 800×400，左右各 8px 白边（每侧 1%，总裁剪面积 2% < 旧阈值 3%）
      final canvas = img.Image(width: 800, height: 400);
      img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        canvas,
        x1: 8,
        y1: 0,
        x2: 791,
        y2: 399,
        color: img.ColorRgb8(45, 50, 60),
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, equals(784));
      expect(decoded.height, equals(400));
    });

    test('顶底深色出血 + 左右白边：四边独立探测只裁左右白边', () async {
      // 顶底满幅深色出血（亮度约 50），仅左右各 12px 纯白边；
      // 并在左上/右上角点入深色出血块，模拟四角均值 < 235 的场景。
      final canvas = img.Image(width: 400, height: 300);
      img.fill(canvas, color: img.ColorRgb8(50, 50, 55));
      img.fillRect(
        canvas,
        x1: 0,
        y1: 0,
        x2: 11,
        y2: 299,
        color: img.ColorRgb8(250, 250, 250),
      );
      img.fillRect(
        canvas,
        x1: 388,
        y1: 0,
        x2: 399,
        y2: 299,
        color: img.ColorRgb8(250, 250, 250),
      );
      // 顶部最边缘 2px 用深色覆盖角落，确保四角亮度拉低但左右列整体仍为白边
      img.fillRect(
        canvas,
        x1: 0,
        y1: 0,
        x2: 11,
        y2: 1,
        color: img.ColorRgb8(40, 40, 40),
      );
      img.fillRect(
        canvas,
        x1: 388,
        y1: 0,
        x2: 399,
        y2: 1,
        color: img.ColorRgb8(40, 40, 40),
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, equals(376));
      expect(decoded.height, equals(300));
    });

    test('长条漫左右白边含少量噪点（>2 点但在 1% 容错内）仍可正常裁剪', () async {
      // 300×4000 长条漫，stepY = 8，共 500 采样点，1% 容错 = 5 点。
      // 在左右白边同一列上放 4 个对齐步长 8 的深色噪点（旧阈值 >2 会直接失败）。
      final canvas = img.Image(width: 300, height: 4000);
      img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        canvas,
        x1: 10,
        y1: 0,
        x2: 289,
        y2: 3999,
        color: img.ColorRgb8(60, 70, 80),
      );
      for (final y in [80, 800, 1600, 2400]) {
        canvas.setPixelRgb(4, y, 20, 20, 20);
        canvas.setPixelRgb(295, y, 20, 20, 20);
      }
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, equals(280));
      expect(decoded.height, equals(4000));
    });

    test('无白边正常画面原样返回，不触发重编码', () async {
      final canvas = img.Image(width: 240, height: 320);
      img.fill(canvas, color: img.ColorRgb8(80, 90, 100));
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      expect(output, equals(input));
    });

    test('高亮彩色背景（如亮黄天空）不会被误判成白边裁掉', () async {
      // RGB(255, 255, 160) 亮度高达 244，但色度差 95 > 28，属于彩色画面而非白边。
      final canvas = img.Image(width: 300, height: 300);
      img.fill(canvas, color: img.ColorRgb8(255, 255, 160));
      img.fillRect(
        canvas,
        x1: 0,
        y1: 60,
        x2: 299,
        y2: 299,
        color: img.ColorRgb8(50, 70, 90),
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      expect(output, equals(input));
    });

    test('最外侧 1px 扫描黑线紧邻白边时，连同 1px 杂线一并裁干净', () async {
      final canvas = img.Image(width: 300, height: 240);
      img.fill(canvas, color: img.ColorRgb8(252, 252, 252));
      // 中央内容区：左右各 12px 白边
      img.fillRect(
        canvas,
        x1: 12,
        y1: 0,
        x2: 287,
        y2: 239,
        color: img.ColorRgb8(45, 55, 65),
      );
      // 最左 1px 与最右 1px 画上深灰扫描边线（非纯黑非纯白）
      img.fillRect(
        canvas,
        x1: 0,
        y1: 0,
        x2: 0,
        y2: 239,
        color: img.ColorRgb8(90, 90, 90),
      );
      img.fillRect(
        canvas,
        x1: 299,
        y1: 0,
        x2: 299,
        y2: 239,
        color: img.ColorRgb8(90, 90, 90),
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, equals(276));
      expect(decoded.height, equals(240));
    });

    test('带透明留边的 PNG 漫画页也能正常裁掉透明边，且内部透明区保留 Alpha 不黑底', () async {
      final canvas = img.Image(width: 300, height: 240, numChannels: 4);
      img.fill(canvas, color: img.ColorRgba8(120, 130, 140, 0));
      img.fillRect(
        canvas,
        x1: 15,
        y1: 0,
        x2: 284,
        y2: 239,
        color: img.ColorRgba8(40, 50, 60, 255),
      );
      // 画面内部保留一块透明区域（alphaBlend: false 才能真正覆盖为透明），验证编码保留 Alpha 通道
      img.fillRect(
        canvas,
        x1: 100,
        y1: 80,
        x2: 140,
        y2: 120,
        color: img.ColorRgba8(0, 0, 0, 0),
        alphaBlend: false,
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, equals(270));
      expect(decoded.height, equals(240));
      expect(decoded.numChannels, equals(4));
      expect(decoded.getPixel(100, 100).a, equals(0));
    });

    test('2 通道灰度+透明 PNG 也能裁掉透明边并保留 Alpha 通道', () async {
      final canvas = img.Image(width: 300, height: 240, numChannels: 2);
      img.fill(canvas, color: img.ColorRgba8(128, 128, 128, 0));
      img.fillRect(
        canvas,
        x1: 15,
        y1: 0,
        x2: 284,
        y2: 239,
        color: img.ColorRgba8(60, 60, 60, 255),
        alphaBlend: false,
      );
      img.fillRect(
        canvas,
        x1: 100,
        y1: 80,
        x2: 140,
        y2: 120,
        color: img.ColorRgba8(0, 0, 0, 0),
        alphaBlend: false,
      );
      final input = Uint8List.fromList(img.encodePng(canvas));

      final output = await autoCropComicBorder(input);
      final decoded = img.decodeImage(output)!;

      expect(decoded.width, equals(270));
      expect(decoded.height, equals(240));
      expect(decoded.hasAlpha, isTrue);
      expect(decoded.getPixel(100, 100).a, equals(0));
    });

    test('多帧 GIF 动图即使带白边也不做静态裁剪，原样返回保护动效', () async {
      final frame1 = img.Image(width: 160, height: 160);
      img.fill(frame1, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        frame1,
        x1: 20,
        y1: 20,
        x2: 139,
        y2: 139,
        color: img.ColorRgb8(30, 30, 30),
      );
      final frame2 = img.Image(width: 160, height: 160);
      img.fill(frame2, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        frame2,
        x1: 20,
        y1: 20,
        x2: 139,
        y2: 139,
        color: img.ColorRgb8(80, 80, 80),
      );
      frame1.addFrame(frame2);
      final input = Uint8List.fromList(img.encodeGif(frame1));

      final output = await autoCropComicBorder(input);
      expect(output, equals(input));
    });
  });

  group('ReaderImageProvider 不可变 key 契约', () {
    tearDown(() {
      appdata.settings['autoCropBorders'] = false;
    });

    test('切换 autoCropBorders 后新旧 Provider 不相等且旧实例 key 不突变', () {
      appdata.settings['autoCropBorders'] = false;
      final before = ReaderImageProvider('img1', 'src', 'cid1', 'eid1', 1);
      final beforeKey = before.key;
      final beforeHash = before.hashCode;

      appdata.settings['autoCropBorders'] = true;
      final after = ReaderImageProvider('img1', 'src', 'cid1', 'eid1', 1);

      expect(before.key, equals(beforeKey));
      expect(before.hashCode, equals(beforeHash));
      expect(before == after, isFalse);
      expect(before.autoCropEnabled, isFalse);
      expect(after.autoCropEnabled, isTrue);
    });

    test('bumpReloadVersion 后新旧 Provider 不相等，触发重载', () {
      final before = ReaderImageProvider('img2', 'src', 'cid1', 'eid1', 1);
      ReaderImageProvider.bumpReloadVersion(before.cacheKey);
      final after = ReaderImageProvider('img2', 'src', 'cid1', 'eid1', 1);

      expect(before == after, isFalse);
      expect(after.reloadVersion, equals(before.reloadVersion + 1));
    });
  });

  group('无痕模式（incognitoMode）', () {
    tearDown(() {
      appdata.settings['incognitoMode'] = false;
      appdata.searchHistory.clear();
    });

    test('开启无痕模式时不写入搜索历史', () {
      appdata.searchHistory.clear();
      appdata.settings['incognitoMode'] = true;

      appdata.addSearchHistory('secret_query');
      expect(appdata.searchHistory, isEmpty);
    });
  });
}
