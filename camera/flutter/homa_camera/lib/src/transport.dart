import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

String _identity() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// کلید مشترک فقط در مخزن امن سیستم‌عامل نگهداری می‌شود.
class CameraTransport {
  CameraTransport(this.config);
  final Map<String, dynamic> config;
  final _aes = AesGcm.with256bits();
  final _viewer = _identity();
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 2)
    ..findProxy = ((_) => 'DIRECT');
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  MqttServerClient? _mqtt;
  StreamSubscription<dynamic>? _subscription;
  bool closed = false;
  String route = '';
  SecretKey get _key => SecretKey(base64Decode(config['key'] as String));

  Future<String> _seal(Map<String, dynamic> value) async {
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(value)),
      secretKey: _key,
      aad: utf8.encode('homa-camera-v1:request'),
    );
    return base64Encode(box.concatenation());
  }

  Future<Map<String, dynamic>> _open(String value, String rid) async {
    final bytes = base64Decode(value);
    if (bytes.length > 300000 || bytes.length < 28)
      throw const FormatException();
    final plain = await _aes.decrypt(
      SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16),
      secretKey: _key,
      aad: utf8.encode('homa-camera-v1:response'),
    );
    final response = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    final timestamp = (response['ts'] as num).toDouble();
    if (response['rid'] != rid ||
        (DateTime.now().millisecondsSinceEpoch / 1000 - timestamp).abs() > 30) {
      throw const FormatException('پاسخ قدیمی یا نامعتبر');
    }
    return response;
  }

  Future<Map<String, dynamic>> request(
    String op, {
    String? camera,
    bool externalOnly = false,
  }) async {
    if (closed) throw StateError('اتصال بسته است');
    if (!externalOnly) {
      try {
        final rid = _identity();
        final box = await _seal({
          'op': op,
          'camera': camera,
          'rid': rid,
          'viewer': _viewer,
          'ts': DateTime.now().millisecondsSinceEpoch / 1000,
        });
        final uri = Uri.parse('${config['local']}/v1/request');
        final response = await (() async {
          final request = await _http.postUrl(uri);
          request.headers.contentType = ContentType.json;
          final body = utf8.encode(jsonEncode({'box': box}));
          request.contentLength = body.length;
          request.add(body);
          final reply = await request.close();
          if (reply.statusCode != 200)
            throw const HttpException('Gateway rejected request');
          final text = await utf8.decoder.bind(reply).join();
          return _open((jsonDecode(text) as Map)['box'] as String, rid);
        })()
            .timeout(const Duration(seconds: 3));
        route = 'شبکهٔ خانه';
        return response;
      } catch (_) {
        if (closed) rethrow;
      }
    }
    await _connectMqtt();
    final rid = _identity();
    final box = await _seal({
      'op': op,
      'camera': camera,
      'rid': rid,
      'viewer': _viewer,
      'ts': DateTime.now().millisecondsSinceEpoch / 1000,
    });
    final completer = Completer<Map<String, dynamic>>();
    _pending[rid] = completer;
    try {
      final builder = MqttClientPayloadBuilder()..addUTF8String(box);
      _mqtt!.publishMessage(
        '${config['topic']}/request',
        MqttQos.atLeastOnce,
        builder.payload!,
        retain: false,
      );
      final result = await completer.future.timeout(
        const Duration(seconds: 20),
      );
      route = 'اتصال بیرونی رمزگذاری‌شده';
      return result;
    } finally {
      _pending.remove(rid);
    }
  }

  Future<void> _connectMqtt() async {
    if (_mqtt?.connectionStatus?.state == MqttConnectionState.connected) return;
    await _subscription?.cancel();
    _mqtt?.disconnect();
    final id = 'homa-view-${_identity().substring(0, 12)}';
    final client = MqttServerClient.withPort(
      config['broker'] as String,
      id,
      (config['broker_port'] as num).toInt(),
    )
      ..logging(on: false)
      ..secure = config['tls'] == true
      ..keepAlivePeriod = 20
      ..connectTimeoutPeriod = 6000;
    _mqtt = client;
    client.setProtocolV311();
    client.connectionMessage =
        MqttConnectMessage().withClientIdentifier(id).startClean();
    await client
        .connect(
          config['broker_user'] as String?,
          config['broker_password'] as String?,
        )
        .timeout(const Duration(seconds: 8));
    if (closed ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      client.disconnect();
      throw StateError('اتصال بیرونی برقرار نشد');
    }
    _subscription = client.updates!.listen((messages) async {
      for (final message in messages) {
        try {
          final packet = message.payload as MqttPublishMessage;
          if (packet.header?.retain == true) continue;
          final raw = MqttPublishPayload.bytesToStringAsString(
            packet.payload.message,
          );
          // پاسخ تنها به درخواست تصادفیِ جاری تعلق دارد؛ retained و بازپخش پذیرفته نمی‌شوند.
          for (final entry in _pending.entries.toList()) {
            try {
              final response = await _open(raw, entry.key);
              if (!entry.value.isCompleted) entry.value.complete(response);
              break;
            } catch (_) {
              /* پیام متعلق به این درخواست نیست. */
            }
          }
        } catch (_) {
          /* دادهٔ بروکر عمومی بدون اعتبار نادیده گرفته می‌شود. */
        }
      }
    });
    final subscribed = Completer<void>();
    final topic = '${config['topic']}/response/$_viewer';
    client.onSubscribed = (value) {
      if (value == topic && !subscribed.isCompleted) subscribed.complete();
    };
    client.subscribe(topic, MqttQos.atLeastOnce);
    await subscribed.future.timeout(const Duration(seconds: 6));
  }

  void close() {
    closed = true;
    _http.close(force: true);
    _subscription?.cancel();
    _mqtt?.disconnect();
    for (final item in _pending.values) {
      if (!item.isCompleted) item.completeError(StateError('اتصال بسته شد'));
    }
    _pending.clear();
  }
}
