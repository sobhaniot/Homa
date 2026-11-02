import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/core/connection.dart';
import 'package:homa_mobile/core/settings.dart';
import 'package:homa_mobile/main.dart';

import 'connection_test.dart' show MemoryStore, FakeLink, catalog;

const broker = {
  'version': 1,
  'host': 'broker.emqx.io',
  'port': 8883,
  'tls': true,
  'enabled': true,
  'requires_auth': false,
};

void main() {
  test('بروکر قدیمی/دستی بدون دریافت از رزبری مسیر جایگزین نیست', () async {
    final settings = PhoneSettings.fromJson(const PhoneSettings().toJson());
    final attempts = <String>[];
    final c = PhoneController(
      store: MemoryStore(settings: settings),
      linkFactory: () => FakeLink(false, attempts),
      retryDelay: const Duration(days: 1),
    );
    addTearDown(c.dispose);
    await c.start();
    expect(attempts, ['192.168.1.55']);
    expect(c.status, contains('ابتدا'));
  });
  test('کاتالوگ محلی بروکر و TLS را ذخیره می‌کند و بیرون خانه از کش استفاده می‌شود', () async {
    final store = MemoryStore(), attempts = <String>[], links = <FakeLink>[];
    var localWorks = true;
    final c = PhoneController(
      store: store,
      linkFactory: () {
        final link = FakeLink(localWorks || links.length > 1, attempts);
        links.add(link);
        return link;
      },
      retryDelay: const Duration(days: 1),
    );
    addTearDown(c.dispose);
    await c.start();
    links.first.receive!(
      'homa/${c.settings.installation}/catalog/state',
      jsonEncode({...catalog(c), 'external_broker': broker}),
    );
    await Future<void>.delayed(Duration.zero);
    expect(c.settings.external.host, 'broker.emqx.io');
    expect(c.settings.external.tls, true);
    expect(store.value.externalFromServer, true);
    final saved = PhoneSettings.fromJson(store.value.toJson());
    expect(saved.external.port, 8883);
    expect(saved.external.tls, true);
    localWorks = false;
    await c.reconnect();
    expect(c.route, 'external');
    expect(attempts.last, 'broker.emqx.io');
  });
  test('پیام بروکر عمومی نمی‌تواند نشانی مقصد را بازنویسی کند', () async {
    final attempts = <String>[], links = <FakeLink>[];
    final c = PhoneController(
      store: MemoryStore(
        settings: PhoneSettings(externalReceivedAt: DateTime.utc(2026)),
      ),
      linkFactory: () {
        final l = FakeLink(links.isNotEmpty, attempts);
        links.add(l);
        return l;
      },
    );
    addTearDown(c.dispose);
    await c.start();
    links.last.receive!(
      'homa/${c.settings.installation}/catalog/state',
      jsonEncode({...catalog(c), 'external_broker': broker}),
    );
    expect(c.settings.external.host, 'test.mosquitto.org');
  });
  test('حالت غیرفعال/نیازمند رمز مسیر بیرونی نمی‌سازد و تغییر خانه کش را بی‌اعتبار می‌کند', () async {
    for (final change in [
      {'enabled': false},
      {'requires_auth': true},
    ]) {
      final settings = const PhoneSettings().withServerBroker({
        ...broker,
        ...change,
      });
      expect(
        settings
            .withLocal(const Endpoint('192.168.1.2', 1883), 'other')
            .externalFromServer,
        false,
      );
      final attempts = <String>[];
      final c = PhoneController(
        store: MemoryStore(settings: settings),
        linkFactory: () => FakeLink(false, attempts),
        retryDelay: const Duration(days: 1),
      );
      await c.start();
      expect(attempts, ['192.168.1.55']);
      c.dispose();
    }
  });
  testWidgets('بروکر خارجی فقط متن است و فرم فقط اتصال داخلی را دارد', (
    tester,
  ) async {
    final c = PhoneController(store: MemoryStore());
    addTearDown(c.dispose);
    await tester.pumpWidget(HomaApp(controller: c, autoStart: false));
    await tester.tap(find.text('تنظیمات').last);
    await tester.pumpAndSettle();
    final button = find.text('تنظیم اتصال داخلی و شناسهٔ خانه');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      findsNWidgets(3),
    );
    expect(find.text('آدرس خارجی'), findsNothing);
    expect(find.text('پورت خارجی'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
