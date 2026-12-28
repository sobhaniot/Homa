import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/motion_card.dart';

void main() {
  testWidgets('کارت فقط با انتخاب کاربر حالت را تغییر می‌دهد', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MotionCard(
      state: const {'mode': 'off', 'motion': false, 'cooldown': 60},
      configure: (mode, cooldown) async { calls++; return {'mode': mode}; },
      reset: () async => {},
      openSettings: () {},
    ))));
    expect(find.text('بدون حرکت'), findsOneWidget);
    expect(calls, 0);
    await tester.tap(find.text('فقط پایش'));
    await tester.pump();
    expect(calls, 1);
  });

  testWidgets('قطع API با وضعیت امن اشتباه نمی‌شود', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MotionCard(
      state: const {'error': '404'},
      configure: (_, _) async => {},
      reset: () async => {},
      openSettings: () {},
    ))));
    expect(find.text('وضعیت دزدگیر در دسترس نیست'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'آلارم فعال'));
    expect(button.onPressed, isNull);
  });
}
