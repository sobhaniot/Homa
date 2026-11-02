import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/module_command_buttons.dart';

void main() {
  testWidgets('چراغ تمام عرض و مستطیلی با گوشهٔ کم‌گرد است', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: ModuleCommandButtons(
                fields: const [
                  {
                    'key': 'LampCommand',
                    'action': true,
                    'choices': [
                      {'value': 1, 'label': 'چراغ ۱'},
                    ],
                  },
                ],
                send: (_) async {
                  calls++;
                  return {'sent': true, 'queued': false};
                },
              ),
            ),
          ),
        ),
      ),
    );
    final button = find.byType(OutlinedButton);
    expect(tester.getSize(button).width, 320);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(54));
    final shape =
        tester.widget<OutlinedButton>(button).style!.shape!.resolve({})
            as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(8));
    expect(calls, 0);
  });
  testWidgets('در حال ارسال لمس دوباره بی‌اثر است و خطا خودکار تکرار نمی‌شود', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModuleCommandButtons(
            fields: const [
              {
                'key': 'LampCommand',
                'action': true,
                'choices': [
                  {'value': 1, 'label': 'چراغ ۱'},
                ],
              },
            ],
            send: (values) {
              calls++;
              return pending.future;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('چراغ ۱'));
    await tester.pump();
    await tester.tap(find.text('چراغ ۱'));
    expect(calls, 1);
    pending.completeError(StateError('قطع اتصال'));
    await tester.pumpAndSettle();
    expect(find.textContaining('قطع اتصال'), findsOneWidget);
    expect(calls, 1);
  });
  testWidgets('پاسخ صف به اشتباه ارسال مستقیم نمایش داده نمی‌شود', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModuleCommandButtons(
            fields: const [
              {
                'key': 'LampCommand',
                'action': true,
                'choices': [
                  {'value': 1, 'label': 'چراغ ۱'},
                ],
              },
            ],
            send: (_) async => {'queued': true, 'device_acknowledged': false},
          ),
        ),
      ),
    );
    await tester.tap(find.text('چراغ ۱'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('ارسال مستقیم توسط سرور تأیید نشد'),
      findsOneWidget,
    );
    expect(find.textContaining('فرمان مستقیم ارسال شد'), findsNothing);
  });
  testWidgets('فرمان با یک لمس بدون تأیید اضافه؛ بازسازی کارت بی‌اثر است', (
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
              return {
                'sent': true,
                'queued': false,
                'device_acknowledged': false,
              };
            },
          ),
        ),
      ),
    );
    expect(sent, isEmpty);
    await tester.tap(find.text('چراغ ۱'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('در صف ارسال'), findsNothing);
    expect(find.textContaining('فرمان مستقیم ارسال شد'), findsOneWidget);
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
              return {
                'sent': true,
                'queued': false,
                'device_acknowledged': false,
              };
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
