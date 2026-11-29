import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:homa_control/core/storage/telemetry_database.dart';
import 'package:homa_control/core/raspberry_service.dart';

import 'dart:convert';

void main() {
  sqfliteFfiInit();
  test('خاموشی در آرشیو رایانه بدون اتصال به رزبری قابل خواندن است', () async {
    final db = TelemetryDatabase(path: inMemoryDatabasePath);
    final payload = {
      'event_id': 'power-test',
      'last_seen': 1000,
      'boot_time': 1100,
      'duration_seconds': 100,
    };
    await db.commitAlertPage('stream', [
      {
        'id': 1,
        'ts': 1200,
        'event_id': 'power-test',
        'module_id': 'system-power',
        'kind': 'raised',
        'payload': jsonEncode(payload),
      },
    ], 1);
    final service = RaspberryService(database: db);
    expect(service.isConnected, false);
    expect((await service.powerHistory()).single['duration_seconds'], 100);
    expect(await db.alertCheckpoint('stream'), 1);
    await service.dispose();
  });
  test('آرشیو هشدار اتمیک و بدون تکرار است و با بازشدن حفظ می‌شود', () async {
    final db = TelemetryDatabase(path: inMemoryDatabasePath);
    final row = <String, dynamic>{
      'id': 1,
      'ts': 1000,
      'event_id': 'event',
      'module_id': 'fridge',
      'kind': 'raised',
      'payload': '{"level":"critical"}',
    };
    await db.commitAlertPage('stream', [row], 1);
    await db.commitAlertPage('stream', [row], 1);
    expect(await db.alertCheckpoint('stream'), 1);
    expect(await db.readAlerts(moduleId: 'fridge'), hasLength(1));
    await expectLater(
      db.commitAlertPage('stream', [
        {...row, 'id': 2, 'kind': 'bad'},
      ], 2),
      throwsFormatException,
    );
    expect(await db.alertCheckpoint('stream'), 1);
    await expectLater(
      db.commitAlertPage('stream', [], 2),
      throwsFormatException,
    );
    await db.close();
  });
}
