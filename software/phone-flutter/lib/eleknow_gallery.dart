import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'alarm_gallery.dart';

// مجوز شخصی وردپرس فقط در حافظهٔ این نشست می‌ماند.
Future<void> openEleknowGallery(BuildContext context) async {
  var user = '', password = '';
  final approved = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: const Text('آرشیو الکنو'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(decoration: const InputDecoration(labelText: 'نام کاربری وردپرس'),
        onChanged: (value) => user = value.trim(), autocorrect: false),
      TextField(decoration: const InputDecoration(labelText: 'رمز برنامهٔ وردپرس'),
        obscureText: true, autocorrect: false, enableSuggestions: false,
        onChanged: (value) => password = value.trim()),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('لغو')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ورود')),
    ],
  ));
  if (approved != true || !context.mounted) return;
  if (user.isEmpty || user.contains(':') || password.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نام کاربری و رمز برنامه را وارد کنید')));
    return;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final auth = 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
  password = '';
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

