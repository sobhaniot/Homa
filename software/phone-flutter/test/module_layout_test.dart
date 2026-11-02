import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homa_mobile/module_layout.dart';
import 'package:homa_mobile/core/settings.dart';

void main() {
  final module = ModuleProfile(
    'test',
    'آزمون',
    30,
    columns: 5,
    fields: [
      {
        'key': 'x',
        'label': 'دما',
        'type': 'number',
        'visible': true,
        'min': 0,
        'max': 100,
      },
      {'key': 'hidden', 'label': 'مخفی', 'visible': false},
      {
        'key': 'cmd',
        'label': 'فرمان',
        'action': true,
        'choices': [
          {'label': 'چراغ', 'value': 1},
        ],
      },
    ],
  );
  test('ترتیب محلی فیلد و فرمان یکپارچه است؛ تعریف مرکزی تغییر نمی‌کند', () {
    final items = moduleItems(module, {
      'item_order': ['field:x', 'action:cmd:1', 'field:deleted'],
    });
    expect(items.map((i) => i['id']).toList(), ['field:x', 'action:cmd:1']);
    expect(module.fields.first['max'], 100);
    expect(moduleItems(module, {}), hasLength(2));
  });
  testWidgets('منوی چیدمان فقط ترتیب و ستون برمی‌گرداند', (tester) async {
    Map<String, dynamic>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await editModuleLayout(context, module, {});
              },
              child: const Text('باز'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('باز'));
    await tester.pumpAndSettle();
    expect(find.text('ستون‌ها'), findsOneWidget);
    expect(find.byType(ReorderableListView), findsOneWidget);
    await tester.tap(find.text('ذخیره'));
    await tester.pumpAndSettle();
    expect(result!.keys.toSet(), {'field_columns', 'item_order'});
    expect(result!['field_columns'], 2);
  });
}
