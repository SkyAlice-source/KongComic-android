import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/appdata.dart';

void main() {
  setUp(() => appdata.settings['theme_mode'] = 'system');
  tearDown(() => appdata.settings['theme_mode'] = 'system');

  Widget host(
    Widget child, {
    double textScale = 1.0,
    Brightness brightness = Brightness.light,
    bool amoled = false,
  }) {
    return MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: brightness,
        scaffoldBackgroundColor: amoled ? kcAmoledBackground : null,
      ),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: inner!,
      ),
      home: Scaffold(body: Center(child: child)),
    );
  }

  group('阶段二：大字号无障碍（1.5x / 2.0x）零溢出回归', () {
    testWidgets('KcPillChip 在 1.5x 与 2.0x 字号下不裁切不溢出，且维持 ≥48dp 命中区', (
      tester,
    ) async {
      for (final scale in [1.5, 2.0]) {
        for (final surface in [false, true]) {
          await tester.pumpWidget(
            host(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KcPillChip(
                    label: '已启用',
                    selected: true,
                    surface: surface,
                    onTap: () {},
                  ),
                  const SizedBox(width: kcSpaceSm),
                  KcPillChip(
                    label: '一个很长的漫画源分类筛选标签名称',
                    selected: false,
                    surface: surface,
                    count: 128,
                    onTap: () {},
                  ),
                ],
              ),
              textScale: scale,
            ),
          );
          expect(tester.takeException(), isNull);
          for (final finder in [find.byType(KcPillChip).first, find.byType(KcPillChip).last]) {
            expect(
              tester.getSize(finder).height,
              greaterThanOrEqualTo(kcMinTapTarget),
            );
          }
        }
      }
    });

    testWidgets('KcChoiceTabBar 在 1.5x 与 2.0x 字号下自动撑开不溢出', (tester) async {
      for (final scale in [1.5, 2.0]) {
        await tester.pumpWidget(
          host(
            SizedBox(
              width: 320,
              child: KcChoiceTabBar(
                labels: const ['条漫模式', '翻页模式', '双页拼页'],
                index: 0,
                onChanged: (_) {},
              ),
            ),
            textScale: scale,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(KcChoiceTabBar)).height,
          greaterThanOrEqualTo(kcDialogTabHeight),
        );
      }
    });
  });

  group('阶段二：平板 / 横屏断点（≥600dp / ≥840dp）与三套外观适配', () {
    testWidgets('NetworkError 在手机竖屏、平板竖屏、宽屏横屏 + 2.0x 字号下均无溢出', (
      tester,
    ) async {
      final viewports = <Size>[
        const Size(390, 844), // 手机竖屏 (<600dp)
        const Size(768, 1024), // 平板竖屏 (≥600dp)
        const Size(1024, 768), // 宽屏横屏 (≥840dp)
      ];
      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        appdata.settings['theme_mode'] = 'amoled';
        await tester.pumpWidget(
          host(
            NetworkError(
              message: 'SocketException: Connection timed out',
              retry: () {},
              withAppbar: false,
            ),
            textScale: 2.0,
            brightness: Brightness.dark,
            amoled: true,
          ),
        );
        expect(tester.takeException(), isNull);
      }
    });
  });
}
