import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/core/push_client.dart';

void main() {
  test('ثبت اعلان فقط HTTPS در شبکهٔ خصوصی است', () {
    expect(
      pushEndpoint('https://192.168.1.55:8443', 'register').toString(),
      'https://192.168.1.55:8443/api/push/register',
    );
    for (final base in [
      'http://192.168.1.55:8080',
      'https://example.com',
      'https://8.8.8.8',
      'https://user:password@192.168.1.55',
      'https://192.168.1.55/?token=secret',
    ]) {
      expect(() => pushEndpoint(base, 'register'), throwsFormatException);
    }
    expect(
      () => pushEndpoint('https://192.168.1.55', 'arbitrary'),
      throwsFormatException,
    );
  });
}
