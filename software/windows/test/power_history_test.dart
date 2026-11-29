import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/power_history_page.dart';

void main() {
  testWidgets('تاریخچه با زمان تقریبی و خطای دریافت در صفحه باریک خواناست', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fonts = FontLoader('Roboto')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('C:/Windows/Fonts/tahoma.ttf').readAsBytesSync(),
          ),
        ),
      );
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: PowerHistoryPage(
          load: () async => [
            {
              'last_seen': 1800000000,
              'boot_time': 1800000900,
              'detected': 1800001000,
              'duration_seconds': 900,
              'previous_service_stopped': true,
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('زمان‌ها تقریبی‌اند'), findsOneWidget);
    expect(find.textContaining('۱۵'), findsNothing);
    expect(find.textContaining('15 دقیقه'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(PowerHistoryPage),
      matchesGoldenFile('preview-power-history.png'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PowerHistoryPage(load: () async => throw StateError('offline')),
      ),
    );
    await tester.pumpAndSettle();
    // تعویض کلید، وضعیت قبلی را از صفحهٔ خطا جدا می‌کند.
    await tester.pumpWidget(
      MaterialApp(
        home: PowerHistoryPage(
          key: const ValueKey('error'),
          load: () async => throw StateError('offline'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('دریافت تاریخچه ممکن نشد'), findsOneWidget);
    expect(find.text('هنوز خاموشی احتمالی ثبت نشده است'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
