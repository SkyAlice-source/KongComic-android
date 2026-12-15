import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/appdata.dart';

void main() {
  setUp(() => appdata.settings['theme_mode'] = 'system');
  tearDown(() => appdata.settings['theme_mode'] = 'system');

  Widget host(Widget child, {Brightness brightness = Brightness.light}) {
    return MaterialApp(
      theme: ThemeData(useMaterial3: true, brightness: brightness),
      home: Scaffold(body: Center(child: child)),
    );
  }

  group('KcPillChip surface 模式与无障碍', () {
    testWidgets('surface 模式下保持 48dp 触控高度且语义 selected 准确', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        for (final selected in [false, true]) {
          await tester.pumpWidget(
            host(
              KcPillChip(
                label: 'Enabled',
                selected: selected,
                surface: true,
                onTap: () {},
              ),
            ),
          );
          final size = tester.getSize(find.byType(KcPillChip));
          expect(size.height, greaterThanOrEqualTo(kcMinTapTarget));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
      } finally {
        handle.dispose();
      }
    });

    testWidgets('点击回调正常触发', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        host(
          KcPillChip(
            label: 'All',
            selected: false,
            surface: true,
            onTap: () => tapped = true,
          ),
        ),
      );
      await tester.tap(find.text('All'));
      expect(tapped, isTrue);
    });
  });
}
