import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/mosaic_board.dart';

void main() {
  testWidgets('جابه‌جایی با نگه‌داشتن دستگیره فقط ترتیب محلی را ذخیره می‌کند', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MosaicBoard(
              modules: [
                {'id': 'a', 'name': 'الف'},
                {'id': 'b', 'name': 'ب'},
              ],
              load: () async => {
                'a': {'tile_width': 240, 'tile_height': 180, 'order': 0},
                'b': {'tile_width': 240, 'tile_height': 180, 'order': 1},
              },
              save: (m) async {
                writes.add(m);
              },
              builder: (m) => Text('${m['name']}'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('drag-a'))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('tile-b'))),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('drop-line-b')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(writes.map((m) => m['id']).toList(), ['b', 'a']);
  });
  testWidgets(
    'گوشی دستگیرهٔ تغییر اندازه ندارد و ابعاد قدیمی نادیده گرفته می‌شوند',
    (tester) async {
      final writes = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MosaicBoard(
                modules: [
                  {
                    'id': 'a',
                    'name': 'تست',
                    'tile_width': 999,
                    'tile_height': 1500,
                  },
                ],
                load: () async => {
                  'a': {'tile_width': 240, 'tile_height': 180, 'order': 0},
                },
                save: (m) async {
                  writes.add(m);
                },
                builder: (m) => const Text('تست'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('tile-a'))).width,
        isNot(240),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('tile-a'))).height,
        lessThan(180),
      );
      expect(writes, isEmpty);
      expect(find.byKey(const ValueKey('resize-a')), findsNothing);
      expect(find.byIcon(Icons.open_in_full), findsNothing);
      expect(writes, isEmpty);
    },
  );
}
