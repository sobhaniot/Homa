import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:homa_control/core/storage/telemetry_database.dart';

void main() {
  sqfliteFfiInit();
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
