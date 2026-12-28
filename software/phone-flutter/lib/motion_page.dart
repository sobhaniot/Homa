import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'alarm_gallery.dart';
import 'eleknow_gallery.dart';

/// کنترل صدای محلی؛ هیچ درخواست ریستی به رزبری نمی‌فرستد.
class MotionSound {
  static const _channel = MethodChannel('homa/push');
  static Future<bool> isPlaying() async {
    try { return await _channel.invokeMethod<bool>('motionSoundState') ?? false; }
    on MissingPluginException { return false; }
    on PlatformException { return false; }
  }
  static Future<void> stop() => _channel.invokeMethod<void>('stopMotionSound');
}

/// رنگ گارد از حالت نگهبانی و صدای همین گوشی خوانده می‌شود.
class MotionGuardButton extends StatefulWidget {
  const MotionGuardButton({super.key, required this.load, required this.onPressed, this.enabled = true});
  final Future<Map<String, dynamic>> Function() load;
  final VoidCallback onPressed;
  final bool enabled;
  @override
  State<MotionGuardButton> createState() => _MotionGuardButtonState();
}

class _MotionGuardButtonState extends State<MotionGuardButton> {
  Timer? timer;
  String? mode;
  bool sounding = false, loading = false;
  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      refresh();
      timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    }
  }
  Future<void> refresh() async {
    if (loading || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    loading = true;
    final playing = await MotionSound.isPlaying();
    String? next;
    try { next = (await widget.load())['mode'] as String?; } catch (_) { /* وضعیت نامعلوم */ }
    if (mounted) setState(() { mode = next; sounding = playing; });
    loading = false;
  }
  @override
  void dispose() { timer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'دزدگیر',
    icon: Icon(Icons.security, color: sounding ? Colors.redAccent :
      mode == 'alarm' ? Colors.tealAccent : mode == 'monitor' ? Colors.amber : null),
    onPressed: widget.onPressed,
  );
}

/// حالت دزدگیر مرجعش رزبری است؛ بازخوانی فرمان عملیاتی نمی‌فرستد.
class MotionPage extends StatefulWidget {
  const MotionPage({super.key, required this.load, required this.configure, this.request, this.soundPlaying = MotionSound.isPlaying, this.stopSound = MotionSound.stop});
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)? request;
  final Future<Map<String, dynamic>> Function() load;
  final Future<bool> Function() soundPlaying;
  final Future<void> Function() stopSound;
  final Future<Map<String, dynamic>> Function(String, int) configure;
  @override
  State<MotionPage> createState() => _MotionPageState();
}

class _MotionPageState extends State<MotionPage> {
  Map<String, dynamic> state = {};
  String? error;
  Timer? timer;
  bool busy = false;
  bool sounding = false;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => refresh());
  }
  Future<void> refresh() async {
    final playing = await widget.soundPlaying();
    if (mounted && playing != sounding) setState(() => sounding = playing);
    if (busy) return;
    busy = true;
    try {
      final result = await widget.load();
      if (mounted) setState(() { state = result; error = null; });
    } catch (_) {
      if (mounted) setState(() => error = 'ارتباط با رزبری برقرار نیست');
    } finally { busy = false; }
  }
  Future<void> stopSound() async {
    try {
      await widget.stopSound();
      if (mounted) setState(() => sounding = false);
    } catch (_) {
      if (mounted) setState(() => error = 'توقف صدای گوشی ناموفق بود');
    }
  }
  Future<void> action(Future<Map<String, dynamic>> Function() run) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await run();
      if (mounted) setState(() { state = result; error = null; });
    } catch (_) {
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
      for (final entry in const {'off':'غیرفعال', 'monitor':'فقط پایش', 'alarm':'هشدار فعال'}.entries)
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
      if (sounding)
        FilledButton(onPressed: stopSound, child: const Text('توقف هشدار')),
      if (widget.request != null)
        TextButton.icon(icon: const Icon(Icons.photo_library_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => AlarmGallery(request: widget.request!))),
          label: const Text('تصاویر دزدگیر')),
      TextButton.icon(icon: const Icon(Icons.cloud_outlined),
        onPressed: () => openEleknowGallery(context), label: const Text('آرشیو الکنو')),
      if (error != null) Text(error!, style: const TextStyle(color: Colors.orange)),
    ]),
  );
}
