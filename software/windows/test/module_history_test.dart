import 'package:flutter/material.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/core/storage/telemetry_database.dart';
import 'package:homa_control/modules/module_history.dart';
import 'package:homa_control/charts/temperature_chart.dart';

class _HistoryDb extends TelemetryDatabase {
  String? requested;
  @override
  Future<List<TelemetryRecord>> readRange({
    required String moduleId,
    required DateTime from,
    required DateTime to,
    int limit = 600,
  }) async {
    requested = moduleId;
    return [
      for (var i = 0; i < 3; i++)
        TelemetryRecord(
          moduleId: moduleId,
          receivedAt: to.subtract(Duration(minutes: 3 - i)),
          payload: '{"Temp":${22 + i},"Gas":${180 + i}}',
        ),
    ];
  }
}

void main() {
  testWidgets('راهنمای یخچال نمونهٔ مربع رنگ دارد نه نام رنگ', (tester) async {
    final font = FontLoader('Roboto')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('C:/Windows/Fonts/tahoma.ttf').readAsBytesSync(),
          ),
        ),
      );
    await font.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              child: ModuleHistory(
                database: _HistoryDb(),
                module: {
                  'id': 'refrigerator',
                  'ui': {
                    'fields': [
                      {'key': 'TempIn'},
                      {'key': 'TempOut'},
                    ],
                  },
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('فیروزه‌ای: داخل     زرد: بیرون'), findsNothing);
    for (final entry in {
      'دمای داخل': const Color(0xFF60E0CD),
      'دمای بیرون': const Color(0xFFFFC97B),
    }.entries) {
      final swatch = find.byKey(ValueKey('history-swatch-${entry.key}'));
      expect(tester.getSize(swatch), const Size(14, 14));
      expect(
        tester
            .widget<ColoredBox>(
              find.descendant(of: swatch, matching: find.byType(ColoredBox)),
            )
            .color,
        entry.value,
      );
      expect(find.text(entry.key), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(ModuleHistory),
      matchesGoldenFile('preview-fridge-legend.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('دما و گاز از آرشیو همان ماژول و روی محورهای جدا رسم می‌شوند', (
    tester,
  ) async {
    final db = _HistoryDb();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ModuleHistory(
              database: db,
              module: {
                'id': 'underground',
                'ui': {
                  'fields': [
                    {'key': 'Temp'},
                    {'key': 'Gas'},
                  ],
                },
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(db.requested, 'underground');
    final charts = tester
        .widgetList<TemperatureChart>(find.byType(TemperatureChart))
        .toList();
    expect(charts.length, 2);
    expect(charts[0].points.length, 3);
    expect(charts[0].points.first.inside, 22);
    expect(charts[1].points.first.inside, 180);
    expect(charts[0].axisLabel, isNot(charts[1].axisLabel));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
