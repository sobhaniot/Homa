import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// ثبت توکن فقط روی HTTPS داخلی با اعتماد به گواهی اختصاصی رزبری انجام می‌شود.
Uri pushEndpoint(String base, String action) {
  final uri = Uri.tryParse(base);
  final ip = uri == null ? null : InternetAddress.tryParse(uri.host);
  final raw = ip?.rawAddress;
  final private =
      ip?.isLoopback == true ||
      (raw?.length == 4 &&
          (raw![0] == 10 ||
              (raw[0] == 192 && raw[1] == 168) ||
              (raw[0] == 172 && raw[1] >= 16 && raw[1] <= 31)));
  if (uri == null ||
      !private ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('آدرس باید HTTPS و IP شبکهٔ داخلی رزبری باشد');
  }
  if (![
    'register',
    'unregister',
    'test',
    'status',
    'alerts',
    'alert-history',
    'power-history',
    'motion',
    'ack',
  ].contains(action)) {
    throw const FormatException('عملیات نامعتبر');
  }
  return uri.replace(path: '/api/push/$action');
}

class PushClient {
  static const channel = MethodChannel('homa/push');
  final String installation, base;
  PushClient(this.base, this.installation);
  static Future<Map<String, dynamic>> alertRequest(
    String host,
    String installation,
    String action, [
    String? event,
  ]) async {
    final state = await channel.invokeMapMethod<String, dynamic>('state') ?? {};
    final saved = state['server_url'] as String? ?? '';
    return PushClient(
      saved.isEmpty ? 'https://$host:8443' : saved,
      installation,
    ).request(action, {...state, 'event_id': ?event});
  }

  static Future<void> refreshRegistration(
    String host,
    String installation,
  ) async {
    if (!Platform.isAndroid) return;
    try {
      final state =
          await channel.invokeMapMethod<String, dynamic>('state') ?? {};
      if (state['enabled'] != true || state['configured'] != true) return;
      final fresh =
          await channel
              .invokeMapMethod<String, dynamic>('refreshToken')
              .timeout(const Duration(seconds: 10)) ??
          {};
      final saved = fresh['server_url'] as String? ?? '';
      final base = saved.isEmpty ? 'https://$host:8443' : saved;
      await PushClient(base, installation).request('register', fresh);
    } catch (_) {
      // خاموشی رزبری یا اینترنت مانع بازشدن اپ نمی‌شود؛ بازگشت بعدی دوباره ثبت می‌کند.
    }
  }

  Future<Map<String, dynamic>> request(
    String action, [
    Map<String, dynamic>? state,
  ]) async {
    final uri = pushEndpoint(base, action);
    final certificate = await rootBundle.load('assets/homa-push-ca.pem');
    final context = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(
        certificate.buffer.asUint8List(
          certificate.offsetInBytes,
          certificate.lengthInBytes,
        ),
      );
    final client = HttpClient(context: context)
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client
          .openUrl(state == null ? 'GET' : 'POST', uri)
          .timeout(const Duration(seconds: 8));
      request.followRedirects = false;
      if (state != null) {
        if (action == 'register') {
          await channel.invokeMethod('registrationConfig', {
            'installation': installation,
            'server_url': base,
          });
        }
        request.headers.contentType = ContentType.json;
        final payload = utf8.encode(
          jsonEncode({
            'installation': installation,
            'device_id': state['device_id'],
            'device_secret': state['device_secret'],
            if (action == 'register') 'token': state['token'],
            if (action == 'ack') 'event_id': state['event_id'],
            if (action == 'motion') 'motion': state['motion'],
          }),
        );
        // سرور طول صریح بدنه می‌خواهد؛ طول برحسب بایت است، نه تعداد حروف فارسی.
        request.contentLength = payload.length;
        request.add(payload);
      }
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final raw = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('درخواست اعلان پذیرفته نشد (${response.statusCode})');
      }
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } finally {
      client.close(force: true);
    }
  }
}
