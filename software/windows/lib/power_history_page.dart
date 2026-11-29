import 'package:flutter/material.dart';

import 'archive/persian_date.dart';

/// تاریخچهٔ برآورد خاموشی؛ هیچ زمان یا علت قطعی ادعا نمی‌شود.
class PowerHistoryPage extends StatefulWidget {
  const PowerHistoryPage({
    super.key,
    required this.load,
    this.source = 'رزبری',
  });
  final Future<List<Map<String, dynamic>>> Function() load;
  final String source;
  @override
  State<PowerHistoryPage> createState() => _PowerHistoryPageState();
}

class _PowerHistoryPageState extends State<PowerHistoryPage> {
  List<Map<String, dynamic>> rows = [];
  bool busy = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await widget.load();
      if (mounted) setState(() => rows = result);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'دریافت تاریخچه ممکن نشد؛ اتصال را بررسی کنید.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String date(dynamic value) {
    if (value is! num) return 'نامشخص';
    final d = PersianDate.tehran(
      DateTime.fromMillisecondsSinceEpoch((value * 1000).round(), isUtc: true),
    );
    return '${PersianDate.format(d)} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String duration(dynamic value) {
    if (value is! num) return 'نامشخص (اختلاف ساعت)';
    final seconds = value.round();
    return '${seconds ~/ 3600} ساعت و ${(seconds % 3600) ~/ 60} دقیقه و ${seconds % 60} ثانیه';
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('خاموشی‌های احتمالی'),
        actions: [
          IconButton(
            tooltip: 'تازه‌سازی',
            onPressed: busy ? null : refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'قطع برق، هنگ و ری‌استارت قابل تفکیک قطعی نیستند؛ زمان‌ها تقریبی‌اند.',
                  ),
                  const SizedBox(height: 8),
                  Text('آخرین ۵۰۰ رخداد · ${widget.source}'),
                  if (error.isNotEmpty)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        busy
                            ? 'در حال دریافت…'
                            : error.isNotEmpty
                            ? 'تاریخچه در دسترس نیست'
                            : 'هنوز خاموشی احتمالی ثبت نشده است',
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'خاموشی احتمالی و راه‌اندازی مجدد',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                const SizedBox(height: 12),
                                Text('آخرین فعالیت: ${date(row['last_seen'])}'),
                                Text(
                                  'شروع راه‌اندازی: ${date(row['boot_time'])}',
                                ),
                                Text(
                                  'فاصلهٔ تقریبی: ${duration(row['duration_seconds'])}',
                                ),
                                Text('زمان ثبت: ${date(row['detected'])}'),
                                if (row['previous_service_stopped'] == true)
                                  const Text(
                                    'سرویس قبلاً متوقف شده بود؛ احتمال راه‌اندازی برنامه‌ریزی‌شده وجود دارد.',
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
