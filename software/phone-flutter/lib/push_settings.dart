import 'dart:io';

import 'package:flutter/material.dart';

import 'core/push_client.dart';
import 'ui.dart';

class PushSettingsCard extends StatefulWidget {
  final String localHost, installation;
  const PushSettingsCard({
    super.key,
    required this.localHost,
    required this.installation,
  });
  @override
  State<PushSettingsCard> createState() => _PushSettingsCardState();
}

class _PushSettingsCardState extends State<PushSettingsCard>
    with WidgetsBindingObserver {
  late final TextEditingController address;
  Map<String, dynamic> state = {};
  bool busy = false;
  String message = 'در حال بررسی تنظیمات اعلان…';
  @override
  void initState() {
    super.initState();
    address = TextEditingController(text: 'https://${widget.localHost}:8443');
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState value) {
    if (value == AppLifecycleState.resumed && !busy) refresh();
  }

  Future<void> refresh() async {
    if (!Platform.isAndroid) {
      if (mounted) {
        setState(() => message = 'اعلان FCM مخصوص نسخهٔ اندروید گوشی است.');
      }
      return;
    }
    try {
      final result =
          await PushClient.channel.invokeMapMethod<String, dynamic>('state') ??
          {};
      if (!mounted) return;
      setState(() {
        state = result;
        if (result['server_url'] is String &&
            (result['server_url'] as String).isNotEmpty) {
          address.text = result['server_url'];
        }
        message = result['configured'] != true
            ? 'فایل تنظیمات Firebase هنوز در این نسخه موجود نیست.'
            : result['enabled'] != true
            ? 'اعلان‌ها غیرفعال‌اند.'
            : result['permission'] != true
            ? 'مجوز نمایش اعلان در اندروید داده نشده است.'
            : 'اعلان گوشی فعال است؛ ثبت رزبری را با دکمهٔ زیر تازه کنید.';
      });
    } catch (_) {
      if (mounted) setState(() => message = 'بررسی تنظیمات اعلان موفق نبود.');
    }
  }

  Future<void> act(String action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      pushEndpoint(
        address.text.trim(),
        action == 'enable' ? 'register' : action,
      );
      await PushClient.channel.invokeMethod('serverUrl', address.text.trim());
      final client = PushClient(address.text.trim(), widget.installation);
      final native =
          await PushClient.channel.invokeMapMethod<String, dynamic>(
            action == 'enable' ? 'enable' : 'state',
          ) ??
          {};
      if (action == 'enable') {
        final result = await client.request('register', native);
        message = result['configured'] == true
            ? 'گوشی در رزبری ثبت شد؛ اکنون اعلان آزمایشی بفرستید.'
            : 'گوشی ثبت شد، ولی کلید ارسال FCM هنوز در رزبری تنظیم نشده است.';
        state = native;
      } else if (action == 'test') {
        await client.request('test', native);
        message = 'آزمون در صف اعلان قرار گرفت؛ دریافت واقعی را در نوار اعلان گوشی بررسی کنید.';
      } else {
        try {
          await client.request('unregister', native);
        } finally {
          await PushClient.channel.invokeMethod('disable');
          state = {...native, 'enabled': false};
        }
        message = 'اعلان‌ها غیرفعال شدند.';
      }
    } catch (error) {
      message = error is FormatException ? error.message : 'عملیات اعلان موفق نبود؛ اتصال داخلی، گواهی و تنظیمات Firebase را بررسی کنید.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Glass(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'اعلان‌های گوشی',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Text(message, style: const TextStyle(height: 1.7)),
        const SizedBox(height: 16),
        TextField(
          controller: address,
          enabled: !busy,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(
            labelText: 'آدرس HTTPS داخلی رزبری',
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed:
                  busy || !Platform.isAndroid || state['configured'] != true
                  ? null
                  : () => act('enable'),
              icon: const Icon(Icons.notifications_active),
              label: const Text('فعال‌سازی و ثبت گوشی'),
            ),
            OutlinedButton(
              onPressed: busy || state['enabled'] != true
                  ? null
                  : () => act('test'),
              child: const Text('اعلان آزمایشی'),
            ),
            TextButton(
              onPressed: busy || state['enabled'] != true
                  ? null
                  : () => act('unregister'),
              child: const Text('غیرفعال‌سازی'),
            ),
          ],
        ),
      ],
    ),
  );
}
