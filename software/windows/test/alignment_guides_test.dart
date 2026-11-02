import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/ui/alignment_guides.dart';
import 'package:homa_control/ui/mosaic_board.dart';

void main() {
  test('چسبندگی نزدیک‌ترین لبه تا ۸ پیکسل و رهاشدن بیرون آن', () {
    expect(snapCoordinate(395, [400, 420]), 400);
    expect(snapCoordinate(392, [400]), 400);
    expect(snapCoordinate(391, [400]), 391);
    expect(snapCoordinate(430, [400]), 430);
    expect(
      snapTranslation(const Rect.fromLTWH(6, 7, 340, 360), [
        const Rect.fromLTWH(0, 0, 340, 360),
      ]),
      const Offset(-6, -7),
    );
  });

  testWidgets(
    'لبهٔ پایین می‌چسبد، راهنما هنگام حرکت ظاهر و پس از رهاکردن حذف می‌شود',
    (tester) async {
      final writes = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MosaicBoard(
                modules: const [
                  {'id': 'a', 'name': 'الف'},
                  {'id': 'b', 'name': 'ب'},
                ],
                load: () async => {
                  'a': {'tile_width': 340, 'tile_height': 360},
                  'b': {'tile_width': 340, 'tile_height': 400},
                },
                builder: (m) => Text('${m['name']}'),
                save: (m) async => writes.add(m),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('resize-a'))),
      );
      await gesture.moveBy(const Offset(-20, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(-16, 16));
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('tile-a'))).height, 400);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is AlignmentGuides,
        ),
        findsOneWidget,
      );
      expect(writes, isEmpty);
      await gesture.moveBy(const Offset(-14, 14));
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('tile-a'))).height, 410);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is AlignmentGuides,
        ),
        findsNothing,
      );
      expect(writes.single['tile_height'], 410);
      expect(tester.takeException(), isNull);
    },
  );
}
