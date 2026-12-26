import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// کلید اختصاصی فرمان در مخزن امن است؛ فایل خصوصی USB پس از واردشدن حذف می‌شود.
class RemoteControlClient {
  static const _channel = MethodChannel('homa/config');
  final _storage = const FlutterSecureStorage();
  final _cipher = AesGcm.with256bits();
  Map<String, dynamic>? pairing;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  bool get ready => pairing != null;
  String? get device => pairing?['device'] as String?;
  String identity() => List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  void configure(Map<String, dynamic> value, String installation) {
    if (value['version'] != 1 ||
        value['installation'] != installation ||
        value['device'] is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(value['device'] as String) ||
        base64Decode(value['key'] as String).length != 32) {
      throw const FormatException('کلید کنترل نامعتبر است');
    }
    pairing = Map<String, dynamic>.from(value);
  }

  Future<void> load(String installation) async {
    pairing = null;
    try {
      final saved = await _storage.read(key: 'homa-control:$installation');
      if (saved != null) {
        configure(
          Map<String, dynamic>.from(jsonDecode(saved) as Map),
          installation,
        );
      }
      final draft = await _channel.invokeMethod<String>('loadControlPairing');
      if (draft != null) {
        final parsed = Map<String, dynamic>.from(jsonDecode(draft) as Map);
        configure(parsed, installation);
        await _storage.write(
          key: 'homa-control:$installation',
          value: jsonEncode(parsed),
        );
        await _channel.invokeMethod<void>('consumeControlPairing');
      }
    } catch (_) {
      /* نبود کلید یا ابزار در آزمون، کنترل خارجی را باز نمی‌کند. */
    }
  }

  List<int> aad(String direction) => utf8.encode(
    'homa-control-v1:${pairing!['installation']}:$device:$direction',
  );
  Future<String> seal(Map<String, dynamic> data) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(data)),
      secretKey: SecretKey(base64Decode(pairing!['key'] as String)),
      aad: aad('request'),
    );
    return jsonEncode({
      'v': 1,
      'device': device,
      'nonce': base64Encode(box.nonce),
      'box': base64Encode([...box.cipherText, ...box.mac.bytes]),
    });
  }

  Future<void> receive(String raw) async {
    // تاریخچهٔ حداکثر ۵۰۰ رخداد ممکن است از کاتالوگ بزرگ‌تر باشد؛ همچنان سقف دارد.
    if (!ready || raw.length > 1048576) return;
    try {
      final envelope = jsonDecode(raw) as Map;
      if (envelope['v'] != 1 || envelope['device'] != device) return;
      final bytes = base64Decode(envelope['box'] as String),
          nonce = base64Decode(envelope['nonce'] as String);
      if (bytes.length < 16 || nonce.length != 12) return;
      final clear = await _cipher.decrypt(
        SecretBox(
          bytes.sublist(0, bytes.length - 16),
          nonce: nonce,
          mac: Mac(bytes.sublist(bytes.length - 16)),
        ),
        secretKey: SecretKey(base64Decode(pairing!['key'] as String)),
        aad: aad('response'),
      );
      final data = jsonDecode(utf8.decode(clear)) as Map;
      if (data['installation'] != pairing!['installation'] ||
          data['ts'] is! num ||
          !(data['ts'] as num).isFinite ||
          ((DateTime.now().millisecondsSinceEpoch / 1000) - (data['ts'] as num))
                  .abs() >
              30) {
        return;
      }
      final pending = _pending[data['rid']];
      if (pending != null && !pending.isCompleted) {
        pending.complete(Map<String, dynamic>.from(data['result'] as Map));
      }
    } catch (_) {
      /* پاسخ دستکاری‌شده یا نامرتبط پذیرفته نمی‌شود. */
    }
  }

  Future<Map<String, dynamic>> command(
    String module,
    Map<String, dynamic> data,
    void Function(String) send, {
    bool probe = false,
    bool catalog = false,
    bool powerHistory = false,
    bool motion = false,
  }) async {
    if (!ready) throw StateError('کنترل خارجی جفت نشده است');
    final rid = identity(), pending = Completer<Map<String, dynamic>>();
    _pending[rid] = pending;
    try {
      final packet = await seal({
        'rid': rid,
        'ts': DateTime.now().millisecondsSinceEpoch / 1000,
        'installation': pairing!['installation'],
        'op': probe
            ? 'probe'
            : catalog
            ? 'catalog'
            : powerHistory
            ? 'power_history'
            : motion
            ? 'motion'
            : 'settings',
        'module': module,
        'data': data,
      });
      send(packet);
      final result = await pending.future.timeout(const Duration(seconds: 10));
      if (result['error'] != null) throw StateError('${result['error']}');
      return result;
    } on TimeoutException {
      throw StateError('پاسخ نرسید؛ نتیجه نامشخص است و تکرار نشد');
    } finally {
      _pending.remove(rid);
    }
  }
}
