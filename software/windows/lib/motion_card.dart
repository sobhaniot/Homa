import 'package:flutter/material.dart';

/// کارت دزدگیر از همان وضعیت رزبری استفاده می‌کند و بازسازی آن فرمان نمی‌فرستد.
class MotionCard extends StatefulWidget {
  const MotionCard({super.key, required this.state, required this.configure,
    required this.reset, required this.openSettings});
  final Map<String, dynamic> state;
  final Future<Map<String, dynamic>> Function(String, int) configure;
  final Future<Map<String, dynamic>> Function() reset;
  final VoidCallback openSettings;
  @override
  State<MotionCard> createState() => _MotionCardState();
}

class _MotionCardState extends State<MotionCard> {
  bool busy = false;
  String? error;
  Future<void> run(Future<Map<String, dynamic>> Function() action) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try { await action(); }
    catch (_) { if (mounted) setState(() => error = 'نتیجه نامشخص است؛ وضعیت را بررسی کنید'); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final ready = state['mode'] is String;
    final inputError = ready && state['error'] != null;
    final moving = state['motion'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(textDirection: TextDirection.rtl, children: [
        const Expanded(child: Text('دزدگیر', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold))),
        IconButton(tooltip: 'تنظیمات دزدگیر', onPressed: widget.openSettings,
          icon: const Icon(Icons.settings_rounded, color: Color(0xFF60E0CD), size: 28)),
      ]),
      ListTile(contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.circle, color: !ready ? Colors.grey : moving || state['alarm'] == true ? Colors.red : Colors.teal),
        title: Text(!ready ? 'وضعیت دزدگیر در دسترس نیست' : inputError ? 'خطای خواندن GPIO18' : state['alarm'] == true
          ? 'آلارم فعال است' : state['motion'] == null ? 'ورودی نامشخص' : moving ? 'حرکت تشخیص داده شد' : 'بدون حرکت')),
      const SizedBox(height: 12),
      for (final entry in const {'off':'غیرفعال', 'monitor':'فقط پایش', 'alarm':'آلارم فعال'}.entries)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: OutlinedButton.icon(
          onPressed: !ready || busy ? null : () => run(() => widget.configure(entry.key, state['cooldown'] as int? ?? 60)),
          icon: Icon(state['mode'] == entry.key ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          label: Text(entry.value),
        )),
      if (state['alarm'] == true) FilledButton(onPressed: busy ? null : () => run(widget.reset),
        child: const Text('توقف آلارم')),
      if (!ready) const Text('اتصال یا نسخهٔ سرویس رزبری را بررسی کنید.'),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.orange)),
    ]);
  }
}
