import 'package:flutter/material.dart';

import 'archive/persian_date.dart';

/// مشاهدهٔ رخدادها از سرور؛ تأیید مشاهده فقط پس از پاسخ موفق ثبت می‌شود.
class AlertsPage extends StatefulWidget {
  const AlertsPage({
    super.key,
    required this.load,
    required this.acknowledge,
    this.archive,
    this.archiveLabel = 'تاریخچهٔ تغییر وضعیت',
  });
  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function(String) acknowledge;
  final Future<List<Map<String, dynamic>>> Function()? archive;
  final String archiveLabel;
  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  List<Map<String, dynamic>> rows = [];
  bool busy = false, archived = false;
  String error = '', query = '', filter = 'all';
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await (archived ? widget.archive!() : widget.load());
      if (mounted) setState(() => rows = result);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'دریافت هشدارها موفق نبود؛ اتصال رزبری را بررسی کنید.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> acknowledge(Map<String, dynamic> row) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await widget.acknowledge(row['event_id'] as String);
      final result = await widget.load();
      if (mounted) setState(() => rows = result);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'تأیید مشاهده تأیید نشد؛ وضعیت را تازه کنید.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String date(dynamic value) {
    if (value is! num) return '—';
    final time = PersianDate.tehran(
      DateTime.fromMillisecondsSinceEpoch((value * 1000).round(), isUtc: true),
    );
    return '${PersianDate.format(time)} · ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final visible = rows
        .where(
          (row) =>
              (filter == 'all' ||
                  (filter == 'active'
                      ? row['resolved'] == null
                      : row['acknowledged'] != null)) &&
              '${row['name']} ${row['module_id']}'.toLowerCase().contains(
                query.toLowerCase(),
              ),
        )
        .toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('هشدارها و تاریخچه'),
          actions: [
            IconButton(
              tooltip: 'تازه‌سازی',
              onPressed: busy ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: NestedScrollView(
            headerSliverBuilder: (context, innerBoxIsScrolled) => [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.archive != null)
                        SwitchListTile(
                          title: Text(widget.archiveLabel),
                          value: archived,
                          onChanged: busy
                              ? null
                              : (value) {
                                  setState(() {
                                    archived = value;
                                    rows = [];
                                  });
                                  refresh();
                                },
                        ),
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'جستجوی نام یا ماژول',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (value) => setState(() => query = value),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in {
                            'all': 'همه',
                            'active': 'فعال',
                            'seen': 'مشاهده‌شده',
                          }.entries)
                            ChoiceChip(
                              label: Text(entry.value),
                              selected: filter == entry.key,
                              onSelected: (_) =>
                                  setState(() => filter = entry.key),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        archived ? 'آخرین ۵۰۰ تغییر وضعیت · آرشیو فقط خواندنی' : '۱۰۰ رخداد اخیر · تأیید مشاهده، وضعیت واقعی را رفع نمی‌کند.',
                      ),
                      if (error.isNotEmpty)
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            body: Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                Expanded(
                  child: visible.isEmpty
                      ? Center(
                          child: Text(
                            busy ? 'در حال دریافت…' : 'هشداری برای نمایش نیست',
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final row = visible[index];
                            final active = row['resolved'] == null;
                            final level =
                                {
                                  'info': 'اطلاع',
                                  'warning': 'هشدار',
                                  'critical': 'بحرانی',
                                }[row['level']] ??
                                '${row['level'] ?? ''}';
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      '${row['name'] ?? 'هشدار'} · $level',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'ماژول: ${row['module_id']} · ${active ? 'فعال' : 'رفع‌شده'} · ${row['acknowledged'] == null ? 'مشاهده نشده' : 'مشاهده‌شده'}',
                                    ),
                                    Text('شروع: ${date(row['started'])}'),
                                    if (!active)
                                      Text('رفع: ${date(row['resolved'])}'),
                                    if (row['acknowledged'] != null)
                                      Text(
                                        'تأیید مشاهده: ${date(row['acknowledged'])}',
                                      ),
                                    if (row['kind'] != null)
                                      Text(
                                        'تغییر: ${{'raised': 'شروع', 'resolved': 'رفع', 'reminder': 'یادآوری', 'acknowledged': 'تأیید مشاهده'}[row['kind']] ?? row['kind']} · ${date(row['ts'])}',
                                      ),
                                    if (!archived &&
                                        row['acknowledged'] == null)
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: OutlinedButton.icon(
                                          onPressed: busy
                                              ? null
                                              : () => acknowledge(row),
                                          icon: const Icon(Icons.done),
                                          label: const Text('تأیید مشاهده'),
                                        ),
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
      ),
    );
  }
}
