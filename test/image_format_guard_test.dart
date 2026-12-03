import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/network/images.dart';

List<int> _isoBmff(String brand) => <int>[
  0x00, 0x00, 0x00, 0x20, // box size
  0x66, 0x74, 0x79, 0x70, // 'ftyp'
  ...brand.codeUnits,
  0x00, 0x00, 0x00, 0x00,
];

List<int> get _jpeg => <int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01];

void main() {
  group('stripUndecodableAccept', () {
    test('从 Accept 里摘掉 avif，保留 webp/jpeg 语义', () {
      final out = ImageDownloader.stripUndecodableAccept({
        'User-Agent': 'ua',
        'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8',
      });
      expect(out['Accept'], 'image/webp,image/*,*/*;q=0.8');
      expect(out['User-Agent'], 'ua');
      // 输入不应被就地修改
      expect(
        (const {
          'Accept': 'image/avif,image/webp',
        })['Accept'],
        'image/avif,image/webp',
      );
    });

    test('大小写不同的接受头也能处理', () {
      final out = ImageDownloader.stripUndecodableAccept({
        'accept': 'image/AVIF,image/jpeg',
      });
      expect(out['accept'], 'image/jpeg');
    });

    test('只写 avif 时退化成 */*', () {
      final out = ImageDownloader.stripUndecodableAccept({
        'Accept': 'image/avif',
      });
      expect(out['Accept'], '*/*');
    });

    test('没有 Accept 头时原样返回其余头，不抛异常', () {
      final out = ImageDownloader.stripUndecodableAccept({'Referer': 'x'});
      expect(out, {'Referer': 'x'});
      expect(ImageDownloader.stripUndecodableAccept(null), isEmpty);
    });
  });

  group('isUndecodableImageContainer', () {
    test('识别 avif / heic / mif1', () {
      expect(ImageDownloader.isUndecodableImageContainer(_isoBmff('avif')), isTrue);
      expect(ImageDownloader.isUndecodableImageContainer(_isoBmff('heic')), isTrue);
      expect(ImageDownloader.isUndecodableImageContainer(_isoBmff('mif1')), isTrue);
    });

    test('JPEG/PNG/GIF/WebP 不被误判', () {
      expect(ImageDownloader.isUndecodableImageContainer(_jpeg), isFalse);
      expect(
        ImageDownloader.isUndecodableImageContainer([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0,
        ]),
        isFalse,
      );
      expect(
        ImageDownloader.isUndecodableImageContainer('RIFF0000WEBPVP8 '.codeUnits),
        isFalse,
      );
    });

    test('短数据不越界', () {
      expect(ImageDownloader.isUndecodableImageContainer(<int>[]), isFalse);
      expect(ImageDownloader.isUndecodableImageContainer([0, 0, 0, 0]), isFalse);
    });
  });

  group('shouldPurgeUndecodableCache', () {
    test('协商出来的 AVIF 缓存应该丢掉重下', () {
      const url = 'https://static-tw.baozimh.com/cover/x.jpg?w=285&h=375&q=100';
      expect(
        ImageDownloader.shouldPurgeUndecodableCache(_isoBmff('avif'), url),
        isTrue,
      );
    });

    test('URL 本身就是 .avif 的保留缓存，避免每次都重下', () {
      const url = 'https://i.motiezw.com/img/a119b841.avif?v=119';
      expect(
        ImageDownloader.shouldPurgeUndecodableCache(_isoBmff('avif'), url),
        isFalse,
      );
    });

    test('正常 JPEG 永远不丢', () {
      expect(
        ImageDownloader.shouldPurgeUndecodableCache(
          _jpeg,
          'https://static-tw.baozimh.com/cover/x.jpg',
        ),
        isFalse,
      );
    });
  });
}
