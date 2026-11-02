import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// چیدمان خصوصی این نصب؛ مستقل از سرور، ویندوز و تبلت.
class LocalLayout {
  static const channel = MethodChannel('homa/config');
  Future<void> pending = Future.value();
  File get file => File(
    '${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}/HomaPhone/layout.json',
  );
  Future<Map<String, dynamic>> load() async {
    final String? raw = Platform.isAndroid
        ? await channel.invokeMethod<String>('loadLayout')
        : await file.exists()
        ? await file.readAsString()
        : null;
    if (raw == null) return {};
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> save(Map<String, dynamic> module) {
    final work = pending.then((_) async {
      final layouts = await load();
      final value = Map<String, dynamic>.from(
        layouts[module['id']] as Map? ?? {},
      );
      for (final key in [
        'order',
        'tile_width',
        'tile_height',
        'item_order',
        'field_columns',
      ]) {
        if (module.containsKey(key)) value[key] = module[key];
      }
      layouts[module['id']] = value;
      final raw = jsonEncode(layouts);
      if (Platform.isAndroid) {
        await channel.invokeMethod<void>('saveLayout', raw);
      } else {
        await file.parent.create(recursive: true);
        await file.writeAsString(raw, flush: true);
      }
    });
    pending = work.catchError((Object _) {});
    return work;
  }
}
