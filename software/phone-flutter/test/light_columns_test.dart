import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/core/connection.dart';
import 'package:homa_mobile/core/local_layout.dart';
import 'package:homa_mobile/core/settings.dart';
import 'package:homa_mobile/module_details.dart';

import 'connection_test.dart' show MemoryStore;

class TwoColumns extends LocalLayout {
  @override
  Future<Map<String, dynamic>> load() async => {
    '64da274cb2a1:lights': {'field_columns': 2},
  };
}

void main() {
  testWidgets('انتخاب دو ستون، چراغ‌ها را واقعاً دو ستون می‌کند', (
    tester,
  ) async {
    final font = File('C:/Windows/Fonts/tahoma.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = PhoneController(store: MemoryStore());
    addTearDown(controller.dispose);
    controller.modules = [
      const ModuleProfile(
        'lights',
        'چراغ‌ها',
        30,
        columns: 1,
        fields: [
          {
            'key': 'cmd',
            'action': true,
            'choices': [
              {'value': 1, 'label': 'چراغ ۱'},
              {'value': 2, 'label': 'چراغ ۲'},
              {'value': 3, 'label': 'چراغ ۳'},
            ],
          },
        ],
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: ModuleDetails(
          id: 'lights',
          controller: controller,
          layoutStore: TwoColumns(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final one = find.widgetWithText(OutlinedButton, 'چراغ ۱'),
        two = find.widgetWithText(OutlinedButton, 'چراغ ۲'),
        three = find.widgetWithText(OutlinedButton, 'چراغ ۳');
    expect(tester.getTopLeft(one).dy, tester.getTopLeft(two).dy);
    expect(tester.getTopLeft(three).dy, greaterThan(tester.getTopLeft(one).dy));
    expect(tester.getSize(one).width, tester.getSize(two).width);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(ModuleDetails),
      matchesGoldenFile('preview-light-columns.png'),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
