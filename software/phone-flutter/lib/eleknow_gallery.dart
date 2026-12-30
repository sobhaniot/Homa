import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'alarm_gallery.dart';
import 'eleknow_login.dart';

// اطلاعات ورود پس از اعتبارسنجی در مخزن امن دستگاه نگه داشته می‌شود.
Future<void> openEleknowGallery(BuildContext context) async {
  final credentials = await askEleknowCredentials(context);
  if (credentials == null || !context.mounted) return;
  final (user, password) = credentials;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final auth = 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
  Future<Uint8List> call(String method, {String? id, int? offset}) async {
    if (id != null && !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw const FormatException('شناسهٔ نامعتبر');
    }
    const root = '/wp-json/homa-alarm/v1/images';
    final uri = Uri.https('www.eleknow.com', id == null ? root : '$root/$id',
      offset == null ? null : {'offset': '$offset'});
    final req = await client.openUrl(method, uri).timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, auth);
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      await res.drain<void>().timeout(const Duration(seconds: 5));
      throw StateError('HTTP ${res.statusCode}');
    }
    final bytes = BytesBuilder();
    await for (final chunk in res.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > 500000) throw const FormatException('پاسخ بیش از حد بزرگ است');
      bytes.add(chunk);
    }
    final result = bytes.takeBytes();
    if (id != null && method == 'GET' &&
        (res.headers.contentType?.mimeType != 'image/jpeg' || result.length < 4 ||
        result[0] != 255 || result[1] != 216 ||
        result[result.length - 2] != 255 || result.last != 217)) {
      throw const FormatException('JPEG نامعتبر است');
    }
    return result;
  }

  try {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AlarmGallery(
      siteArchive: true,
      original: (id) => call('GET', id: id),
      request: (data) async {
        if (data['action'] == 'images') {
          final result = jsonDecode(utf8.decode(await call('GET', offset: data['offset'] as int))) as Map;
          return {'images': (result['images'] as List).take(20).toList()};
        }
        if (data['action'] == 'delete_image') {
          return Map<String, dynamic>.from(jsonDecode(utf8.decode(
            await call('DELETE', id: data['id'] as String))) as Map);
        }
        throw UnsupportedError('عملیات نامعتبر');
      },
    )));
  } finally { client.close(force: true); }
}

