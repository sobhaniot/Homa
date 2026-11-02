import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/core/raspberry_service.dart';
import 'package:homa_control/core/storage/telemetry_database.dart';

class _LocalDb extends TelemetryDatabase {
  final values = <String, String>{};
  @override
  Future<String?> getSetting(String key) async => values[key];
  @override
  Future<void> saveSetting(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  test('چیدمان آفلاین ویندوز فقط در تنظیمات محلی ذخیره می‌شود', () async {
    final db = _LocalDb(), service = RaspberryService(database: _LocalDb());
    final local = RaspberryService(database: db);
    local.moduleDefinitions = [
      {'id': 'a', 'tile_width': 777, 'order': 7},
    ];
    await local.saveModuleLayout({
      'id': 'a',
      'tile_width': 400,
      'tile_height': 600,
      'order': 0,
    });
    await local.saveModuleLayout({
      'id': 'b',
      'tile_width': 500,
      'tile_height': 700,
      'order': 1,
    });
    final restored = await local.loadModuleLayouts();
    expect(restored['a']['tile_width'], 400);
    expect(restored['b']['tile_width'], 500);
    expect(local.moduleDefinitions.single['tile_width'], 777);
    expect(await service.loadModuleLayouts(), isEmpty);
    await local.dispose();
    await service.dispose();
  });
}
