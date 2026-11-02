import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_control/ui/compact_board.dart';

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('فضای زیر کارت کوتاه بدون هم‌پوشانی پر می‌شود: $direction', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: SingleChildScrollView(
                child: SizedBox(
                  width: 760,
                  child: CompactBoard(
                    children: const [
                      SizedBox(
                        key: ValueKey('lights'),
                        width: 340,
                        height: 320,
                      ),
                      SizedBox(key: ValueKey('air'), width: 400, height: 600),
                      SizedBox(
                        key: ValueKey('fridge'),
                        width: 340,
                        height: 400,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final lights = tester.getRect(find.byKey(const ValueKey('lights')));
      final air = tester.getRect(find.byKey(const ValueKey('air')));
      final fridge = tester.getRect(find.byKey(const ValueKey('fridge')));
      expect(fridge.top, lights.bottom + 16);
      expect(fridge.left, lights.left);
      expect(fridge.overlaps(air), isFalse);
      expect(fridge.overlaps(lights), isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
