import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/motion_page.dart';

void main() {
  testWidgets('خواندن وضعیت فرمان نمی‌فرستد؛ انتخاب کاربر حالت را تغییر می‌دهد', (tester) async {
    var mode = 'off';
    var writes = 0;
    Map<String, dynamic> state() => {'mode': mode, 'cooldown': 60, 'motion': false, 'alarm': false};
    await tester.pumpWidget(MaterialApp(home: MotionPage(
      load: () async => state(),
      configure: (value, _) async { writes++; mode = value; return state(); },
      reset: () async => state(),
    )));
    await tester.pump();
    expect(writes, 0);
    await tester.tap(find.text('آلارم فعال'));
    await tester.pump();
    expect(writes, 1);
    expect(mode, 'alarm');
    await tester.pumpWidget(const SizedBox());
  });
}
