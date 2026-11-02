import 'dart:convert';

import 'package:flutter/material.dart';

import 'core/settings.dart';

/// فقط هندسه و ترتیب محلی است؛ مشخصات و قابلیت فرمان همچنان از سرور می‌آیند.
List<Map<String, dynamic>> moduleItems(
  ModuleProfile module,
  Map<String, dynamic> layout,
) {
  final items = <Map<String, dynamic>>[];
  for (final field in module.fields) {
    if (field['action'] == true) {
      for (final choice in (field['choices'] as List? ?? []).whereType<Map>()) {
        items.add({
          'id': 'action:${field['key']}:${jsonEncode(choice['value'])}',
          'field': field,
          'choice': choice,
        });
      }
    } else if (field['visible'] == true) {
      items.add({'id': 'field:${field['key']}', 'field': field});
    }
  }
  final saved = (layout['item_order'] as List? ?? [])
      .whereType<String>()
      .toList();
  final ranks = {for (var i = 0; i < items.length; i++) items[i]['id']: i};
  items.sort((a, b) {
    final ai = saved.indexOf(a['id'] as String),
        bi = saved.indexOf(b['id'] as String);
    return (ai < 0 ? saved.length + ranks[a['id']]! : ai).compareTo(
      bi < 0 ? saved.length + ranks[b['id']]! : bi,
    );
  });
  return items;
}

Future<Map<String, dynamic>?> editModuleLayout(
  BuildContext context,
  ModuleProfile module,
  Map<String, dynamic> layout,
) async {
  final items = moduleItems(module, layout);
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
                onChanged: (value) => update(() => columns = value ?? 2),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ReorderableListView.builder(
                  itemCount: items.length,
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) => update(() {
                    items.insert(to, items.removeAt(from));
                  }),
                  itemBuilder: (context, index) {
                    final item = items[index],
                        field = item['field'] as Map,
                        choice = item['choice'] as Map?;
                    return ListTile(
                      key: ValueKey(item['id']),
                      title: Text('${choice?['label'] ?? field['label']}'),
                      leading: ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.drag_indicator),
                        ),
                      ),
                      trailing: Icon(
                        choice == null
                            ? Icons.data_object
                            : Icons.touch_app_outlined,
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
