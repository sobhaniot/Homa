import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:homa_control/modules/content_layout.dart';

void main() {
  testWidgets('دستگیره و حرکت کلیکی ترتیب را بدون ذخیره مرکزی تغییر می‌دهند', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => contentLayoutEditor(context, [
                {'key': 'a', 'label': 'اول', 'visible': true},
                {'key': 'b', 'label': 'دوم', 'visible': true},
              ], {}),
              child: const Text('بازکردن'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('بازکردن'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_indicator), findsNWidgets(2));
    await tester.tap(find.byTooltip('پایین').first);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('دوم')).dy,
      lessThan(tester.getTopLeft(find.text('اول')).dy),
    );
    expect(tester.takeException(), isNull);
  });
  test('چیدمان محلی دکمه و فیلد، فراداده را تغییر نمی‌دهد', () {
    final fields = [
      {'key': 'Temp', 'label': 'دما', 'visible': true, 'max': 80},
      {
        'key': 'cmd',
        'action': true,
        'choices': [
          {'value': 1, 'label': 'چراغ'},
        ],
      },
    ];
    final items = contentItems(fields, {
      'item_order': ['action:cmd:1', 'field:Temp'],
    });
    expect(items.first['id'], 'action:cmd:1');
    expect(fields.first['max'], 80);
  });
}
