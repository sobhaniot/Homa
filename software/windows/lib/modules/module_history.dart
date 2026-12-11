import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../charts/temperature_chart.dart';
import '../core/storage/telemetry_database.dart';

/// همهٔ نمودارها از آرشیو SQLite مشترک خوانده می‌شوند، نه از درخواست مستقیم ESP.
class ModuleHistory extends StatefulWidget {
  const ModuleHistory({
    super.key,
    required this.database,
    required this.module,
  });
  final TelemetryDatabase database;
  final Map<String, dynamic> module;
  @override
  State<ModuleHistory> createState() => _ModuleHistoryState();
}

class _ModuleHistoryState extends State<ModuleHistory> {
  Timer? timer;
  List<TelemetryRecord> rows = [];
  int hours = 24, generation = 0;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 10), (_) => load());
  }

  Future<void> load() async {
    final ticket = ++generation;
    try {
      final now = DateTime.now();
      final result = await widget.database.readRange(
        moduleId: widget.module['id'],
        from: now.subtract(Duration(hours: hours)),
        to: now,
        limit: 600,
      );
      if (mounted && ticket == generation) {
        setState(() {
          rows = result;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = '$e');
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    generation++;
    super.dispose();
  }

  List<TemperaturePoint> points(String first, [String? second]) {
    double? value(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');
    final result = <TemperaturePoint>[];
    for (final row in rows) {
      try {
        final data = jsonDecode(row.payload) as Map;
        final a = value(data[first]),
            b = second == null ? null : value(data[second]);
        if ((a?.isFinite ?? false) || (b?.isFinite ?? false)) {
          result.add(
            TemperaturePoint(
              row.receivedAt,
              a?.isFinite == true ? a : null,
              b?.isFinite == true ? b : null,
            ),
          );
        }
      } catch (_) {
        /* پیام نامرتبط یا ناقص، نمونهٔ نمودار نیست. */
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final fields = ((widget.module['ui'] as Map?)?['fields'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final keys = fields.map((f) => f['key']).toSet();
    final series = <(String, String?, String)>[];
    if (keys.contains('TempIn')) {
      series.add((
        'TempIn',
        keys.contains('TempOut') ? 'TempOut' : null,
        'دمای داخل و بیرون (°C)',
      ));
    } else {
      if (keys.contains('Temp')) series.add(('Temp', null, 'دما (°C)'));
      if (keys.contains('Gas')) {
        series.add(('Gas', null, 'مقدار خام سنسور گاز'));
      }
    }
    if (series.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 28),
        const Text(
          'تاریخچهٔ ذخیره‌شده در کامپیوتر',
          style: TextStyle(fontSize: 17),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 8,
          children: [
            for (final period in const [
              (1, '۱ ساعت'),
              (24, '۲۴ ساعت'),
              (168, '۷ روز'),
              (720, '۳۰ روز'),
            ])
              ChoiceChip(
                label: Text(period.$2),
                selected: hours == period.$1,
                onSelected: (_) {
                  setState(() => hours = period.$1);
                  load();
                },
              ),
          ],
        ),
        if (error != null) Text('خواندن تاریخچه ناموفق: $error'),
        for (final item in series) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(item.$3),
          ),
          SizedBox(
            height: 210,
            child: TemperatureChart(
              points: points(item.$1, item.$2),
              axisLabel: item.$3,
            ),
          ),
          if (item.$2 != null)
            const Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _LegendSwatch(color: Color(0xFF60E0CD), label: 'دمای داخل'),
                _LegendSwatch(color: Color(0xFFFFC97B), label: 'دمای بیرون'),
              ],
            ),
        ],
      ],
    );
  }
}

/// مربع واقعی رنگ خط کنار عنوان می‌آید؛ نام رنگ جای نمونهٔ بصری نیست.
class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(
        child: SizedBox(
          key: ValueKey('history-swatch-$label'),
          width: 14,
          height: 14,
          child: ColoredBox(color: color),
        ),
      ),
      const SizedBox(width: 8),
      Text(label),
    ],
  );
}
