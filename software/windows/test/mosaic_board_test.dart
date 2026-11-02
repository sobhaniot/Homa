import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/ui/mosaic_board.dart';

void main() {
  testWidgets(
    'کلیک دستگیره فرمان ندارد و تصویر کشیدن جهت راست‌به‌چپ را حفظ می‌کند',
    (tester) async {
      var commands = 0, saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SingleChildScrollView(
                child: MosaicBoard(
                  modules: const [
                    {'id': 'rtl', 'tile_width': 340, 'tile_height': 360},
                  ],
                  builder: (_) => Row(
                    children: [
                      const Text('عنوان'),
                      TextButton(
                        onPressed: () => commands++,
                        child: const Text('فرمان'),
                      ),
                    ],
                  ),
                  save: (_) async {
                    saves++;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final grip = find.byKey(const ValueKey('drag-rtl'));
      await tester.tap(grip);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feedback-grip-rtl')), findsNothing);
      expect(commands, 0);
      expect(saves, 0);
      final start = tester.getTopLeft(grip) + const Offset(19, 11);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(45, 35));
      await tester.pump();
      final feedback = find.byKey(const ValueKey('feedback-grip-rtl'));
      expect(feedback, findsOneWidget);
      expect(Directionality.of(tester.element(feedback)), TextDirection.rtl);
      expect(
        tester.getTopLeft(feedback),
        start + const Offset(45, 35) - const Offset(19, 11),
      );
      expect(commands, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feedback-grip-rtl')), findsNothing);
      expect(commands, 0);
      expect(saves, 0);
    },
  );
  testWidgets('کشیدن بلوک، ترتیب را بدون تغییر داده یا فرمان ذخیره می‌کند', (
    tester,
  ) async {
    final saved = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MosaicBoard(
              modules: [
                {
                  'id': 'a',
                  'name': 'الف',
                  'tile_width': 340,
                  'tile_height': 360,
                  'order': 0,
                },
                {
                  'id': 'b',
                  'name': 'ب',
                  'tile_width': 340,
                  'tile_height': 360,
                  'order': 1,
                },
              ],
              builder: (m) => Text('${m['name']}'),
              load: () async => {
                'a': {'tile_width': 340, 'tile_height': 360, 'order': 0},
                'b': {'tile_width': 340, 'tile_height': 360, 'order': 1},
              },
              save: (m) async {
                saved.add(Map.from(m));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('جابجایی بلوک'), findsNothing);
    expect(find.text('تغییر اندازه'), findsNothing);
    final grabOffset = const Offset(17, 10);
    final start =
        tester.getTopLeft(find.byKey(const ValueKey('drag-a'))) + grabOffset;
    final end = tester.getCenter(find.byKey(const ValueKey('tile-b')));
    final drag = await tester.startGesture(start);
    await drag.moveTo(end);
    await tester.pump();
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('feedback-grip-a'))),
      end - grabOffset,
    );
    expect(find.byKey(const ValueKey('drop-line-b')), findsOneWidget);
    expect(
      find
          .byType(Opacity)
          .evaluate()
          .any((element) => (element.widget as Opacity).opacity == .22),
      isTrue,
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(saved.map((m) => m['id']).toList(), ['b', 'a']);
    expect(saved.first['order'], 0);
  });
  testWidgets('اندازه با موس تغییر می‌کند و فقط پس از رهاکردن ذخیره می‌شود', (
    tester,
  ) async {
    final saved = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MosaicBoard(
              modules: [
                {
                  'id': 'a',
                  'name': 'الف',
                  'tile_width': 340,
                  'tile_height': 360,
                  'order': 0,
                },
              ],
              builder: (m) => Text('${m['name']}'),
              load: () async => {
                'a': {'tile_width': 340, 'tile_height': 360, 'order': 0},
              },
              save: (m) async {
                saved.add(Map.from(m));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('resize-a'))),
    );
    await gesture.moveBy(const Offset(-80, 80));
    await tester.pump();
    await gesture.moveBy(const Offset(-40, 40));
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('tile-a'))),
      const Size(460, 480),
    );
    expect(saved, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(saved.single['tile_width'], 460);
    expect(saved.single['tile_height'], 480);
  });
}
