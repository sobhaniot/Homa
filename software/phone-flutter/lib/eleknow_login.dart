import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// اطلاعات ورود تنها در مخزن امن دستگاه ذخیره می‌شود.
const _storage = FlutterSecureStorage();
const _key = 'eleknow.gallery.credentials';

Future<(String, String)?> askEleknowCredentials(BuildContext context) async {
  String user = '', password = '';
  String? error;
  try {
    final raw = await _storage.read(key: _key);
    if (raw != null) {
      final data = jsonDecode(raw) as List;
      user = data[0] as String;
      password = data[1] as String;
    }
  } catch (_) {
    error = 'خواندن اطلاعات ذخیره‌شده ممکن نشد.';
  }
  if (!context.mounted) return null;
  return showDialog<(String, String)>(context: context, barrierDismissible: false,
    builder: (_) => _Login(user, password, error));
}

class _Login extends StatefulWidget {
  final String user, password;
  final String? error;
  const _Login(this.user, this.password, this.error);
  @override
  State<_Login> createState() => _LoginState();
}

class _LoginState extends State<_Login> {
  late final _user = TextEditingController(text: widget.user);
  late final _password = TextEditingController(text: widget.password);
  bool _visible = false, _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _error = widget.error;
  }

  Future<void> _login() async {
    final user = _user.text.trim(), password = _password.text.trim();
    if (user.isEmpty || user.contains(':') || password.isEmpty) {
      setState(() => _error = 'نام کاربری و رمز برنامه را وارد کنید.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.https('www.eleknow.com',
          '/wp-json/homa-alarm/v1/images', {'offset': '0'}))
          .timeout(const Duration(seconds: 10));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode('$user:$password'))}');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final status = res.statusCode;
      await res.drain<void>().timeout(const Duration(seconds: 10));
      if (status == 401 || status == 403) {
        if (mounted) setState(() => _error = 'نام کاربری یا رمز نادرست است، یا مجوز آرشیو ندارید.');
        return;
      }
      if (status != 200) {
        if (mounted) setState(() => _error = 'خطای پاسخ الکنو: $status');
        return;
      }
      // فقط اطلاعاتی که سایت پذیرفته است ذخیره می‌شوند.
      try {
        await _storage.write(key: _key, value: jsonEncode([user, password]));
      } catch (_) {
        if (mounted) setState(() => _error = 'ورود معتبر است، اما ذخیرهٔ امن انجام نشد.');
        return;
      }
      if (mounted) Navigator.of(context).pop((user, password));
    } catch (_) {
      if (mounted) setState(() => _error = 'ارتباط با الکنو برقرار نشد؛ اتصال اینترنت را بررسی کنید.');
    } finally {
      client.close(force: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: const Text('آرشیو الکنو'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: _user, autocorrect: false,
        decoration: const InputDecoration(labelText: 'نام کاربری وردپرس')),
      TextField(controller: _password, obscureText: !_visible, autocorrect: false,
        enableSuggestions: false, decoration: InputDecoration(labelText: 'رمز برنامهٔ وردپرس',
          suffixIcon: IconButton(tooltip: _visible ? 'پنهان کردن رمز' : 'نمایش رمز',
            onPressed: () => setState(() => _visible = !_visible),
            icon: Icon(_visible ? Icons.visibility_off : Icons.visibility)))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12),
        child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ])),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('لغو')),
      FilledButton(onPressed: _busy ? null : _login, child: Text(_busy ? 'در حال بررسی…' : 'ورود')),
    ],
  ));
}
