library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'src/transport.dart';
export 'src/transport.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

class HomaCameraPage extends StatefulWidget {
  const HomaCameraPage({super.key, this.initialExternalOnly = false});
  final bool initialExternalOnly;
  @override
  State<HomaCameraPage> createState() => _HomaCameraPageState();
}

class _HomaCameraPageState extends State<HomaCameraPage>
    with WidgetsBindingObserver {
  static const _storage = FlutterSecureStorage();
  CameraTransport? _transport;
  List<Map<String, dynamic>> _cameras = [];
  Map<String, dynamic>? _selected;
  Uint8List? _image;
  DateTime? _captured;
  Timer? _timer;
  bool _busy = false, _active = true, _externalOnly = false;
  int _generation = 0;
  double _interval = 1;
  String _status = 'در حال آماده‌سازی';
  String? _failure;

  @override
  void initState() {
    super.initState();
    _externalOnly = widget.initialExternalOnly;
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    try {
      // فایل جفت‌سازی فقط از فضای خصوصی اپ وارد و بلافاصله حذف می‌شود.
      final support = await getApplicationSupportDirectory();
      final importFile = File('${support.path}/camera-pairing-import.txt');
      if (await importFile.exists()) {
        final code = (await importFile.readAsString()).trim();
        final imported =
            jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(code))))
                as Map<String, dynamic>;
        if (imported['v'] != 1 ||
            base64Decode(imported['key'] as String).length != 32) {
          throw const FormatException('Invalid pairing import');
        }
        await _storage.write(
            key: 'homa.camera.pairing.v1', value: jsonEncode(imported));
        await importFile.delete();
      }
      final raw = await _storage.read(key: 'homa.camera.pairing.v1');
      if (!mounted) return;
      if (raw == null) {
        setState(
          () => _status = 'برای افزودن دوربین، کد اتصال رزبری را وارد کنید',
        );
      } else {
        await _start(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {
      if (mounted)
        setState(
          () => _failure =
              'تنظیمات دوربین قابل خواندن نیست؛ کد اتصال را دوباره وارد کنید',
        );
    }
  }

  Future<void> _start(Map<String, dynamic> config) async {
    _timer?.cancel();
    _transport?.close();
    final generation = ++_generation;
    _busy = false;
    final transport = CameraTransport(config);
    _transport = transport;
    setState(() {
      _image = null;
      _captured = null;
      _status = 'در حال اتصال به رزبری';
      _failure = null;
    });
    try {
      final response = await transport.request(
        'catalog',
        externalOnly: _externalOnly,
      );
      if (!mounted || generation != _generation) return;
      final cameras = (response['cameras'] as List)
          .map((v) => Map<String, dynamic>.from(v as Map))
          .toList();
      setState(() {
        _cameras = cameras;
        _selected = cameras.isEmpty ? null : cameras.first;
        _interval = cameras.isEmpty
            ? 1
            : (cameras.first['refresh_seconds'] as num).toDouble().clamp(
                  0.5,
                  30,
                );
        _status = cameras.isEmpty
            ? 'دوربینی در رزبری تعریف نشده است'
            : transport.route;
      });
      _fetch();
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _failure =
              'ارتباط با رزبری برقرار نشد؛ اتصال شبکه و کد اتصال را بررسی کنید',
        );
      }
    }
  }

  Future<void> _fetch() async {
    final transport = _transport;
    final selected = _selected;
    if (!_active || _busy || selected == null || transport == null) return;
    _timer?.cancel();
    _busy = true;
    final generation = _generation;
    try {
      final result = await transport.request(
        'frame',
        camera: selected['id'] as String,
        externalOnly: _externalOnly,
      );
      if (!mounted || generation != _generation) return;
      if (result['error'] != null) throw StateError(result['error'] as String);
      final captured = DateTime.fromMillisecondsSinceEpoch(
        ((result['captured_at'] as num) * 1000).round(),
      );
      if (DateTime.now().difference(captured).abs() >
          const Duration(seconds: 30)) throw StateError('تصویر قدیمی است');
      final image = base64Decode(result['jpeg'] as String);
      setState(() {
        _image = image;
        _captured = captured;
        _failure = null;
        _status = transport.route;
      });
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => _failure = 'تصویر تازه دریافت نشد؛ در حال تلاش مجدد');
    } finally {
      if (generation == _generation) {
        _busy = false;
        if (mounted && _active)
          _timer = Timer(
            Duration(milliseconds: (_interval * 1000).round()),
            _fetch,
          );
      }
    }
  }

  Future<void> _pair() async {
    final editor = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('اتصال به دوربین‌های خانه'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: editor,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'کد اتصال رزبری',
              helperText:
                  'این کد دسترسی به تصویر را می‌دهد؛ آن را خصوصی نگه دارید',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, editor.text.trim()),
            child: const Text('اتصال'),
          ),
        ],
      ),
    );
    editor.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    try {
      final config = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(value))),
      ) as Map<String, dynamic>;
      final local = Uri.parse(config['local'] as String);
      if (config['v'] != 1 ||
          base64Decode(config['key'] as String).length != 32 ||
          !['http', 'https'].contains(local.scheme) ||
          !local.hasAuthority ||
          !RegExp(r'^homa-camera/[a-f0-9]{32}$')
              .hasMatch(config['topic'] as String)) {
        throw const FormatException();
      }
      await _storage.write(
        key: 'homa.camera.pairing.v1',
        value: jsonEncode(config),
      );
      if (mounted) await _start(config);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('کد اتصال معتبر نیست یا ذخیرهٔ امن در دسترس نیست'),
          ),
        );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) {
      _timer?.cancel();
    } else {
      _fetch();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _timer?.cancel();
    _transport?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xff0b1727),
          appBar: AppBar(
            title: const Text('دوربین‌های خانه'),
            actions: [
              IconButton(
                tooltip: 'تنظیم اتصال',
                onPressed: _pair,
                icon: const Icon(Icons.key),
              ),
              IconButton(
                tooltip: 'اتصال مجدد',
                onPressed: () {
                  final config = _transport?.config;
                  if (config != null)
                    _start(config);
                  else
                    _pair();
                },
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  Color(0xff133c43),
                  Color(0xff111c31),
                  Color(0xff211c3a)
                ],
              ),
            ),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.videocam,
                                  color: Color(0xff54dfc8)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _selected?['name'] as String? ??
                                      'دوربین‌های خانه',
                                  style: const TextStyle(fontSize: 22),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(_status),
                          if (_cameras.length > 1)
                            DropdownButton<String>(
                              value: _selected?['id'] as String?,
                              items: _cameras
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c['id'] as String,
                                      child: Text(c['name'] as String),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                setState(() {
                                  _selected = _cameras.firstWhere(
                                    (c) => c['id'] == value,
                                  );
                                  _interval =
                                      (_selected!['refresh_seconds'] as num)
                                          .toDouble()
                                          .clamp(0.5, 30);
                                  _image = null;
                                  _captured = null;
                                });
                                _generation++;
                                _busy = false;
                                _fetch();
                              },
                            ),
                          const SizedBox(height: 14),
                          AspectRatio(
                            aspectRatio: 16 / 9,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: ColoredBox(
                                color: Colors.black38,
                                child: _image == null
                                    ? Center(
                                        child:
                                            Text(_failure ?? 'در انتظار تصویر'),
                                      )
                                    : Image.memory(
                                        _image!,
                                        gaplessPlayback: true,
                                        fit: BoxFit.contain,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_failure != null)
                            Text(
                              _failure!,
                              style:
                                  const TextStyle(color: Colors.orangeAccent),
                            ),
                          if (_captured != null)
                            Text(
                              'زمان دریافت تصویر: ${_captured!.toLocal().toString().substring(11, 19)}',
                            ),
                          const SizedBox(height: 12),
                          Text(
                            'فاصلهٔ دریافت تصویر: ${_interval.toStringAsFixed(1)} ثانیه',
                          ),
                          Slider(
                            value: _interval.clamp(0.5, 10),
                            min: 0.5,
                            max: 10,
                            divisions: 19,
                            label: '${_interval.toStringAsFixed(1)} ثانیه',
                            onChanged: (value) =>
                                setState(() => _interval = value),
                            onChangeEnd: (_) => _fetch(),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('اتصال بیرونی'),
                            subtitle: const Text(
                              'فعال: دریافت رمزگذاری‌شده از مسیر بیرونی',
                            ),
                            value: _externalOnly,
                            onChanged: (value) {
                              setState(() => _externalOnly = value);
                              final config = _transport?.config;
                              if (config != null) _start(config);
                            },
                          ),
                          if (_transport == null)
                            FilledButton.icon(
                              onPressed: _pair,
                              icon: const Icon(Icons.add_link),
                              label: const Text('واردکردن کد اتصال'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
