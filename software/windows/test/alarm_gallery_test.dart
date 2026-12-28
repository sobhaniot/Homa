import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/alarm_gallery.dart';

void main() {
  for (final site in [false, true]) {
  testWidgets('حذف فقط پس از تأیید و برای تصویر انتخاب‌شده (سایت: $site)', (tester) async {
    final calls = <Map<String, dynamic>>[];
    const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final original = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2cAAAAASUVORK5CYII=');
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(home: AlarmGallery(siteArchive: site,
      original: site ? (id) async { opened.add(id); return original; } : null,
      request: (data) async {
      calls.add(data);
      switch (data['action']) {
        case 'images':
          return {'images': calls.any((c) => c['action'] == 'delete_image')
            ? [] : [{'id': id, 'ts': 1700000000}]};
        case 'thumbnail': return {'data': null};
        case 'image':
          final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2cAAAAASUVORK5CYII=');
          return {'data': base64Encode(bytes), 'total': bytes.length, 'offset': 0};
        case 'delete_image': return {'ok': true};
      }
      throw StateError('unexpected');
    })));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.tap(find.byType(ListTile));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    if (site) expect(opened, [id]);
    await tester.tap(find.text('حذف'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c['action'] == 'delete_image'), false);
    await tester.tap(find.text('لغو'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c['action'] == 'delete_image'), false);
    await tester.tap(find.text('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف').last);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(calls.where((c) => c['action'] == 'delete_image').single['id'], id);
  });
  }
}

