import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => appdata.settings['theme_mode'] = 'system');
  tearDown(() => appdata.settings['theme_mode'] = 'system');

  Widget host(
    Widget child, {
    Brightness brightness = Brightness.light,
    double textScale = 1.0,
  }) {
    return MaterialApp(
      theme: ThemeData(useMaterial3: true, brightness: brightness),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Center(
            child: SizedBox(width: 360, child: child),
          ),
        ),
      ),
    );
  }

  group('ExLibrisStampTicketCard 藏书票分享卡', () {
    testWidgets('展示标题、作者、标签上限、编号与应用名落款', (tester) async {
      await tester.pumpWidget(
        host(
          const ExLibrisStampTicketCard(
            title: '葬送的芙莉莲',
            author: '山田钟人 / 阿部司',
            comicId: '10086',
            tags: ['奇幻', '冒险', '治愈', '多余标签'],
            sealText: '漫蛙',
            appName: 'KongComic',
            coverProvider: null,
            cardBg: Colors.white,
            stampPaperBg: Colors.white,
            fg: Colors.black,
            subFg: Colors.black54,
            accentColor: kcBrandColor,
            hairlineColor: Colors.black12,
            dark: false,
          ),
        ),
      );

      expect(find.text('葬送的芙莉莲'), findsOneWidget);
      expect(find.text('山田钟人 / 阿部司'), findsOneWidget);
      expect(find.text('奇幻'), findsOneWidget);
      expect(find.text('冒险'), findsOneWidget);
      expect(find.text('治愈'), findsOneWidget);
      // 最多展示 3 个标签
      expect(find.text('多余标签'), findsNothing);
      expect(find.text('EX LIBRIS · NO. 10086'), findsOneWidget);
      expect(find.text('KongComic'), findsOneWidget);
    });

    testWidgets('附带阅读进度与推荐语时在大字号与 AMOLED 模式下正常渲染无溢出', (tester) async {
      appdata.settings['theme_mode'] = 'amoled';
      await tester.pumpWidget(
        host(
          const ExLibrisStampTicketCard(
            title: '超长标题测试两行折行场景下的藏书票排版稳定性验证',
            author: '测试作者',
            comicId: '42',
            tags: ['科幻', '机甲', '第三标签'],
            progressLabel: 'EP.12 · P.5',
            note: '分镜张力极强，强烈安利！',
            sealText: '测试源',
            appName: 'KongComic',
            coverProvider: null,
            cardBg: Colors.black,
            stampPaperBg: Colors.black,
            fg: Colors.white,
            subFg: Colors.white70,
            accentColor: Colors.white70,
            hairlineColor: Colors.white24,
            dark: true,
          ),
          brightness: Brightness.dark,
          textScale: 1.5,
        ),
      );

      expect(find.text('EP.12 · P.5'), findsOneWidget);
      expect(find.text('“分镜张力极强，强烈安利！”'), findsOneWidget);
      // 附带进度标签时普通标签收敛到 2 个，避免挤占邮戳空间
      expect(find.text('科幻'), findsOneWidget);
      expect(find.text('机甲'), findsOneWidget);
      expect(find.text('第三标签'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('showKcShareSheet 支持一键开关当前进度标签', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showKcShareSheet(
                    ctx,
                    title: '海贼王',
                    comicId: '999',
                    author: '尾田荣一郎',
                    sourceName: '测试源',
                    tags: const ['热血', '冒险'],
                    progressLabel: 'EP.1100',
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // 默认开启附带进度
      expect(find.text('EP.1100'), findsOneWidget);
      expect(find.text('Include progress · EP.1100'), findsOneWidget);

      // 点击胶囊切换关闭，卡片上的进度标签随之隐藏
      await tester.tap(find.text('Include progress · EP.1100'));
      await tester.pumpAndSettle();
      expect(find.text('EP.1100'), findsNothing);

      // 再次点击重新开启
      await tester.tap(find.text('Include progress · EP.1100'));
      await tester.pumpAndSettle();
      expect(find.text('EP.1100'), findsOneWidget);
    });

    testWidgets('composeOpaqueShareCard 输出不透明实底 PNG，四角与缺口不出现黑底', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        // 源图四角完全透明，只在中心画一块色块模拟透明镂空票根
        canvas.drawRect(
          const Rect.fromLTWH(4, 4, 12, 12),
          Paint()..color = kcBrandColor,
        );
        final pic = recorder.endRecording();
        final src = await pic.toImage(20, 20);
        final pngBytes = await composeOpaqueShareCard(
          src,
          backgroundColor: Colors.white,
          padding: 10,
        );
        src.dispose();
        pic.dispose();

        expect(pngBytes, isNotNull);
        final codec = await ui.instantiateImageCodec(pngBytes!);
        final frame = await codec.getNextFrame();
        final outImg = frame.image;
        expect(outImg.width, 40);
        expect(outImg.height, 40);

        final rgba = await outImg.toByteData(format: ui.ImageByteFormat.rawRgba);
        expect(rgba, isNotNull);
        // 左上角 (0,0) 必须是实底白色 (255, 255, 255, 255)，绝非透明或纯黑
        expect(rgba!.getUint8(0), 255);
        expect(rgba.getUint8(1), 255);
        expect(rgba.getUint8(2), 255);
        expect(rgba.getUint8(3), 255);

        outImg.dispose();
        codec.dispose();
      });
    });

    test('buildShareCardFileName 按漫画标题生成安全文件名并限长', () {
      expect(
        buildShareCardFileName('葬送的芙莉莲', comicId: '10086'),
        '葬送的芙莉莲.png',
      );
      expect(
        buildShareCardFileName('A/B:C*D?E', comicId: '1'),
        'A_B_C_D_E.png',
      );
      expect(
        buildShareCardFileName('', comicId: '286368'),
        'KongComic_286368.png',
      );
      expect(buildShareCardFileName(''), 'KongComic_share.png');
      final longName = buildShareCardFileName('一' * 60);
      expect(longName.endsWith('.png'), isTrue);
      expect(longName.length, lessThanOrEqualTo(44));
    });
  });
}
