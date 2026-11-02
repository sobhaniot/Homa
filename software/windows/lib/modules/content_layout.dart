import 'dart:convert';

import 'package:flutter/material.dart';

/// ترتیب دکمه/فیلد و ستون مختص این ویندوز است؛ مشخصات فیلد قابل بازنویسی نیست.
List<Map<String, dynamic>> contentItems(
  List fields,
  Map<String, dynamic> layout,
) {
  final items = <Map<String, dynamic>>[];
  for (final raw in fields) {
    final f = Map<String, dynamic>.from(raw as Map);
    if (f['action'] == true) {
      for (final c in (f['choices'] as List? ?? []).whereType<Map>()) {
        items.add({
          'id': 'action:${f['key']}:${jsonEncode(c['value'])}',
          'field': f,
          'choice': c,
        });
      }
    } else if (f['visible'] == true) {
      items.add({'id': 'field:${f['key']}', 'field': f});
    }
  }
  final order = (layout['item_order'] as List? ?? [])
      .whereType<String>()
      .toList();
  final ranks = {for (var i = 0; i < items.length; i++) items[i]['id']: i};
  items.sort((a, b) {
    final ai = order.indexOf(a['id'] as String),
        bi = order.indexOf(b['id'] as String);
    return (ai < 0 ? order.length + ranks[a['id']]! : ai).compareTo(
      bi < 0 ? order.length + ranks[b['id']]! : bi,
    );
  });
  return items;
}

Future<Map<String, dynamic>?> contentLayoutEditor(
  BuildContext context,
  List fields,
  Map<String, dynamic> layout,
) {
  final items = contentItems(fields, layout);
  var columns = (layout['field_columns'] as int? ?? 2).clamp(1, 5);
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('چیدمان'),
        content: SizedBox(
          width: 420,
          height: 450,
          child: Column(
            children: [
              DropdownButtonFormField<int>(
                initialValue: columns,
                decoration: const InputDecoration(labelText: 'ستون‌ها'),
                items: [
                  for (var i = 1; i <= 5; i++)
                    DropdownMenuItem(value: i, child: Text('$i')),
                ],
                onChanged: (v) => update(() => columns = v ?? 2),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorderItem: (from, to) =>
                      update(() => items.insert(to, items.removeAt(from))),
                  itemBuilder: (context, index) {
                    final i = items[index];
                    return ListTile(
                      key: ValueKey(i['id']),
                      // دستگیرهٔ مشخص و مسیر جایگزین کلیکی برای مرتب‌سازی.
                      leading: ReorderableDragStartListener(
                        index: index,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Tooltip(
                            message: 'برای جابه‌جایی بکشید',
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(0xFF244550),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF477C83),
                                ),
                              ),
                              child: const Icon(
                                Icons.drag_indicator,
                                color: Color(0xFF60E0CD),
                              ),
                            ),
                          ),
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'بالا',
                            icon: const Icon(Icons.arrow_upward_rounded),
                            onPressed: index == 0
                                ? null
                                : () => update(() {
                                    items.insert(
                                      index - 1,
                                      items.removeAt(index),
                                    );
                                  }),
                          ),
                          IconButton(
                            tooltip: 'پایین',
                            icon: const Icon(Icons.arrow_downward_rounded),
                            onPressed: index == items.length - 1
                                ? null
                                : () => update(() {
                                    items.insert(
                                      index + 1,
                                      items.removeAt(index),
                                    );
                                  }),
                          ),
                        ],
                      ),
                      title: Text(
                        '${(i['choice'] as Map?)?['label'] ?? (i['field'] as Map)['label']}',
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, {
              'field_columns': columns,
              'item_order': items.map((i) => i['id']).toList(),
            }),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    ),
  );
}
