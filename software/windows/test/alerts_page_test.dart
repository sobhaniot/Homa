import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/alerts_page.dart';

void main() {
  setUpAll(() async {
    final font = File('C:/Windows/Fonts/tahoma.ttf');
    if (font.existsSync())
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  Map<String, dynamic> event() => {
    'event_id': 'a' * 32,
    'name': 'دمای یخچال',
    'module_id': 'fridge',
    'level': 'critical',
    'started': 1791000000,
    'resolved': null,
    'acknowledged': null,
  };
  testWidgets('بازشدن فرمان ندارد و تأیید پس از پاسخ ثبت می‌شود', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final row = event();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xff0b1727),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF38D6C5),
            brightness: Brightness.dark,
          ),
        ),
        home: AlertsPage(
          load: () async => [row],
          acknowledge: (_) async {
            calls++;
            row['acknowledged'] = 1791000100;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 0);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('alerts-windows.png'),
    );
    await tester.tap(find.text('تأیید مشاهده'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.widgetWithText(OutlinedButton, 'تأیید مشاهده'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('آرشیو فقط خواندنی و نمایش افقی با متن بزرگ قابل اسکرول است', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(812, 375);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: AlertsPage(
          load: () async => [],
          acknowledge: (_) async {
            calls++;
          },
          archive: () async => [event()],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'تأیید مشاهده'), findsNothing);
    expect(calls, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('خطای سرور تأیید محلی نمی‌سازد', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AlertsPage(
          load: () async => [event()],
          acknowledge: (_) async => throw StateError('offline'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأیید مشاهده'));
    await tester.pumpAndSettle();
    expect(
      find.text('تأیید مشاهده تأیید نشد؛ وضعیت را تازه کنید.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, 'تأیید مشاهده'), findsOneWidget);
  });
}
