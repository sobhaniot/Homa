import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/module_command_buttons.dart';

void main() {
  testWidgets('دکمه مستطیلی تمام عرض ستون را می‌گیرد', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: ModuleCommandButtons(
              fields: const [
                {
                  'key': 'cmd',
                  'action': true,
                  'choices': [
                    {'value': 1, 'label': 'چراغ'},
                  ],
                },
              ],
              send: (_) async {},
            ),
          ),
        ),
      ),
    );
    final finder = find.byType(OutlinedButton);
    expect(tester.getSize(finder).width, 300);
    final button = tester.widget<OutlinedButton>(finder);
    final shape = button.style!.shape!.resolve({}) as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(8));
    expect(tester.getSize(finder).height, greaterThanOrEqualTo(54));
  });
  testWidgets('فرمان با یک کلیک و بدون پرسش؛ بازسازی کارت بی‌اثر است', (
    tester,
  ) async {
    final sent = <Map<String, dynamic>>[];
    final fields = <Map<String, dynamic>>[
      {
        'key': 'LampCommand',
        'action': true,
        'choices': [
          {'value': 1, 'label': 'چراغ ۱'},
        ],
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModuleCommandButtons(
            fields: fields,
            send: (values) async {
              sent.add(values);
            },
          ),
        ),
      ),
    );
    expect(sent, isEmpty);
    await tester.tap(find.text('چراغ ۱'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(sent, [
      {'LampCommand': 1},
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModuleCommandButtons(
            fields: fields,
            enabled: false,
            send: (values) async {
              sent.add(values);
            },
          ),
        ),
      ),
    );
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(sent.length, 1);
  });
}
