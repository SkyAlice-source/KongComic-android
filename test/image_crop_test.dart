import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kong_comic/foundation/appdata.dart';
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
