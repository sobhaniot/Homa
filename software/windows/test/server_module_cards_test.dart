import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/core/raspberry_service.dart';
import 'package:homa_control/modules/server_module_cards.dart';
import 'package:homa_control/ui/glass_card.dart';

void main() {
  testWidgets('کارت مرکزی قاب مشترک و تنظیمات واضح در بالا سمت چپ دارد', (
    tester,
  ) async {
    final service = RaspberryService();
    service.moduleDefinitions = [
      {
        'id': 'refrigerator',
        'name': 'یخچال',
        'online': true,
        'ui': {
          'columns': 1,
          'revision': 'test-only',
          'fields': [
            {
              'key': 'Temp',
              'label': 'دما',
              'type': 'number',
              'value': 8.5,
              'visible': true,
              'editable': true,
            },
          ],
        },
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: ServerModuleCards(service: service),
          ),
        ),
      ),
    );
    expect(find.byType(HomaGlassCard), findsOneWidget);
    expect(find.byType(Card), findsNothing);
    final gear = find.byTooltip('تنظیمات دستگاه');
    expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
    expect(
      tester.getCenter(gear).dx,
      lessThan(tester.getCenter(find.text('یخچال')).dx),
    );
    final button = tester.widget<IconButton>(find.byWidgetPredicate((w)=>w is IconButton&&w.tooltip=='تنظیمات دستگاه'));
    expect(button.style!.foregroundColor!.resolve({}), const Color(0xFF60E0CD));
    expect(button.style!.backgroundColor!.resolve({}), const Color(0xFF244550));

    // فقط بازشدن فرم آزموده می‌شود؛ هیچ تنظیم واقعی به یخچال ارسال نمی‌شود.
    await tester.tap(gear);
    await tester.pumpAndSettle();
    expect(find.text('تنظیمات یخچال'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('انصراف'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await service.dispose();
  });
}
