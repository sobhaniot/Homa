import 'dart:async';
import 'package:flutter/material.dart';
import 'alarm_gallery.dart';
import 'eleknow_gallery.dart';

/// کنترل حالت فقط با انتخاب صریح کاربر انجام می‌شود؛ بازخوانی فرمان نمی‌فرستد.
class MotionPage extends StatefulWidget {
  const MotionPage({super.key, required this.load, required this.configure, required this.reset, this.media});
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)? media;
  final Future<Map<String, dynamic>> Function() load, reset;
  final Future<Map<String, dynamic>> Function(String, int) configure;
  @override
  State<MotionPage> createState() => _MotionPageState();
}

class _MotionPageState extends State<MotionPage> {
  Map<String, dynamic> state = {};
  String? error;
  Timer? timer;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => refresh());
  }
  Future<void> refresh() async {
    if (busy) return;
    busy = true;
    try {
      final result = await widget.load();
      if (mounted) setState(() { state = result; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = 'ارتباط با رزبری برقرار نیست');
    } finally { busy = false; }
  }
  Future<void> action(Future<Map<String, dynamic>> Function() run) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await run();
      if (mounted) setState(() { state = result; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = 'نتیجهٔ درخواست نامشخص است؛ وضعیت را بررسی کنید');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  void dispose() { timer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('دزدگیر')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      ListTile(leading: Icon(Icons.circle, color: state['motion'] == true ? Colors.red : Colors.teal),
        title: Text(state['motion'] == null ? 'وضعیت ورودی نامشخص' :
          state['motion'] == true ? 'حرکت تشخیص داده شد' : 'بدون حرکت'),
        subtitle: Text('GPIO18 · ${state['error'] ?? ''}')),
      for (final entry in const {'off':'غیرفعال', 'monitor':'فقط پایش', 'alarm':'آلارم فعال'}.entries)
        ListTile(leading: Icon(state['mode'] == entry.key ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          title: Text(entry.value), onTap: busy || error != null ? null :
            () => action(() => widget.configure(entry.key, state['cooldown'] as int? ?? 60))),
      ListTile(title: const Text('فاصلهٔ حداقل بین اعلان‌ها'),
        trailing: PopupMenuButton<int>(enabled: !busy && error == null,
          initialValue: state['cooldown'] as int? ?? 60,
          onSelected: (seconds) => action(() => widget.configure(state['mode'] as String, seconds)),
          itemBuilder: (_) => [for (final n in [5, 15, 30, 60, 120, 300, 600, 3600])
            PopupMenuItem(value: n, child: Text('$n ثانیه'))],
          child: Text('${state['cooldown'] ?? 60} ثانیه'))),
      if (state['alarm'] == true)
        FilledButton(onPressed: busy ? null : () => action(widget.reset), child: const Text('توقف آلارم')),
      if (widget.media != null)
        TextButton.icon(icon: const Icon(Icons.photo_library_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => AlarmGallery(request: widget.media!))),
          label: const Text('تصاویر دزدگیر')),
      TextButton.icon(icon: const Icon(Icons.cloud_outlined),
        onPressed: () => openEleknowGallery(context), label: const Text('آرشیو الکنو')),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.orange)),
    ]),
  );
}
