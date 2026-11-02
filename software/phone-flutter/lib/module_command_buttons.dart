import 'package:flutter/material.dart';

/// دکمه‌های لحظه‌ای از تعریف سرور؛ هیچ فرمانی هنگام رسم یا تازه‌سازی ارسال نمی‌شود.
class ModuleCommandButtons extends StatefulWidget {
  const ModuleCommandButtons({
    super.key,
    required this.fields,
    required this.send,
    this.enabled = true,
  });
  final List<Map<String, dynamic>> fields;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) send;
  final bool enabled;
  @override
  State<ModuleCommandButtons> createState() => _ModuleCommandButtonsState();
}

class _ModuleCommandButtonsState extends State<ModuleCommandButtons> {
  bool busy = false;
  Future<void> command(Map<String, dynamic> field, Map choice) async {
    // لمس دکمه همان درخواست صریح کاربر است؛ نه پرسش اضافه و نه بازپخش خودکار.
    if (!mounted || busy || !widget.enabled) return;
    setState(() => busy = true);
    try {
      final result = await widget.send({
        field['key'] as String: choice['value'],
      });
      if (result['sent'] != true || result['queued'] != false) {
        throw StateError(
          'ارسال مستقیم توسط سرور تأیید نشد؛ خودکار تکرار نمی‌شود',
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'فرمان مستقیم ارسال شد؛ وضعیت واقعی چراغ تأیید نشده است.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('نتیجهٔ ارسال را بررسی کنید: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final field in widget.fields.where((f) => f['action'] == true))
        for (final choice in (field['choices'] as List? ?? []).whereType<Map>())
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: widget.enabled && !busy
                  ? () => command(field, choice)
                  : null,
              icon: const Icon(Icons.touch_app_outlined),
              label: Text('${choice['label']}'),
            ),
          ),
    ],
  );
}
