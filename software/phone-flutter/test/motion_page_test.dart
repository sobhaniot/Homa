import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/motion_page.dart';

void main() {
  testWidgets('پایش بدون فرمان خودکار و فعال‌سازی با لمس', (tester) async {
    var mode = 'off';
    var writes = 0;
    Map<String, dynamic> state() => {'mode': mode, 'cooldown': 60, 'motion': false, 'alarm': false};
    await tester.pumpWidget(MaterialApp(home: MotionPage(
      load: () async => state(),
      configure: (value, _) async { writes++; mode = value; return state(); },
      soundPlaying: () async => false,
    )));
    await tester.pump();
    expect(writes, 0);
    await tester.tap(find.text('فقط پایش'));
    await tester.pump();
    expect(writes, 1);
    expect(mode, 'monitor');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('توقف هشدار فقط صدا را قطع می‌کند و نگهبانی فعال می‌ماند', (tester) async {
    var playing = true;
    var writes = 0;
    Map<String, dynamic> state() => {'mode': 'alarm', 'cooldown': 60, 'motion': true, 'alarm': true};
    await tester.pumpWidget(MaterialApp(home: MotionPage(
      load: () async => state(),
      configure: (_, _) async { writes++; return state(); },
      soundPlaying: () async => playing,
      stopSound: () async { playing = false; },
    )));
    await tester.pumpAndSettle();
    expect(find.text('توقف هشدار'), findsOneWidget);
    await tester.tap(find.text('توقف هشدار'));
    await tester.pumpAndSettle();
    expect(playing, false);
    expect(writes, 0);
    expect(find.text('هشدار فعال'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
