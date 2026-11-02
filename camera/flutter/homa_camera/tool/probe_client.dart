// آزمون همان کلاینت مشترک اپ‌ها روی تصویر واقعی، بدون وابستگی به رابط کاربری.
import 'dart:convert';
import 'dart:io';
import 'package:homa_camera/src/transport.dart';

Future<void> main(List<String> arguments) async {
  final pairing = File(arguments.first).readAsStringSync().trim();
  final config = jsonDecode(utf8.decode(base64Url.decode(pairing)))
      as Map<String, dynamic>;
  final external = arguments.contains('--external');
  final client = CameraTransport(config);
  try {
    final catalog = await client.request('catalog', externalOnly: external);
    final cameras = catalog['cameras'] as List;
    if (cameras.isEmpty) throw StateError('No configured cameras');
    for (var index = 0; index < 3; index++) {
      final watch = Stopwatch()..start();
      final response = await client.request('frame',
          camera: cameras.first['id'] as String, externalOnly: external);
      if (response['error'] != null) throw StateError(response['error'] as String);
      final bytes = base64Decode(response['jpeg'] as String);
      final output = File(arguments[1]);
      output.writeAsBytesSync(bytes);
      print(jsonEncode({'frame': index+1,'route': client.route,
        'jpeg_bytes': bytes.length,'round_trip_ms': watch.elapsedMilliseconds,
        'output': output.path}));
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  } finally {
    client.close();
  }
}
