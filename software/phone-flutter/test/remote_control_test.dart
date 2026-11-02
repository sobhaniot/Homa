import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/core/remote_control.dart';

void main() {
  test('پاسخ فقط پس از احراز اصالت و تطبیق شناسه پذیرفته می‌شود', () async {
    final client = RemoteControlClient(),
        key = List<int>.generate(32, (i) => i);
    client.configure({
      'version': 1,
      'installation': 'test-house',
      'device': 'a' * 32,
      'key': base64Encode(key),
    }, 'test-house');
    final result = client.command(
      'lights',
      {
        'values': {'LampCommand': 1},
      },
      (packet) async {
        expect(packet, isNot(contains('LampCommand')));
        final envelope = jsonDecode(packet) as Map,
            bytes = base64Decode(envelope['box'] as String);
        final clear = await AesGcm.with256bits().decrypt(
          SecretBox(
            bytes.sublist(0, bytes.length - 16),
            nonce: base64Decode(envelope['nonce'] as String),
            mac: Mac(bytes.sublist(bytes.length - 16)),
          ),
          secretKey: SecretKey(key),
          aad: client.aad('request'),
        );
        final data = jsonDecode(utf8.decode(clear)) as Map;
        final response = await AesGcm.with256bits().encrypt(
          utf8.encode(
            jsonEncode({
              'rid': data['rid'],
              'ts': DateTime.now().millisecondsSinceEpoch / 1000,
              'installation': 'test-house',
              'result': {'sent': true, 'queued': false},
            }),
          ),
          secretKey: SecretKey(key),
          aad: client.aad('response'),
        );
        await client.receive(
          jsonEncode({
            'v': 1,
            'device': 'a' * 32,
            'nonce': base64Encode(response.nonce),
            'box': base64Encode([
              ...response.cipherText,
              ...response.mac.bytes,
            ]),
          }),
        );
      },
    );
    expect(await result, {'sent': true, 'queued': false});
  });
}
