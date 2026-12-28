import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'mqtt/legacy_mqtt_service.dart';
import '../modules/refrigerator/refrigerator_snapshot.dart';

/// ویندوز هیچ MQTT مستقیمی ندارد؛ رزبری جمع‌کننده و بافر است، SQLite ویندوز آرشیو اصلی.
class RaspberryService extends LegacyMqttService {
  RaspberryService({
    super.database,
    this.sessionPath,
    this.syncInterval = const Duration(seconds: 10),
  });
  final String? sessionPath;
  final Duration syncInterval;
  HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);
  Uri? _base;
  String? _token;
  Timer? _timer;
  bool _active = false, _connected = false;
  Future<void>? _inFlight;
  Map<String, dynamic>? module;
  List<Map<String, dynamic>> moduleDefinitions = [];
  bool supportsServerUi = false;
  Map<String, dynamic> contentLayouts = {};
  String? streamId;
  String? _consumer;
  String? syncError;
  bool needsLogin = false;
  bool authRequired = true;
  Map<String, dynamic>? externalBroker;
  DateTime? externalBrokerReceivedAt;
  @override
  bool get isConnected => _connected;

  File get _session => File(
    sessionPath ??
        '${Platform.environment['APPDATA'] ?? Directory.current.path}/Homa/raspberry-session.json',
  );
  Uri _address(String host, int port) =>
      Uri(scheme: 'http', host: host, port: port);

  Future<dynamic> _request(
    String method,
    String path, [
    Map<String, dynamic>? data,
  ]) async {
    final req = await _http
        .openUrl(method, _base!.resolve(path))
        .timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    if (_token != null) req.headers.set('Authorization', 'Bearer $_token');
    if (data != null) {
      // سرور سبک رزبری Content-Length لازم دارد و بدنهٔ chunked را نمی‌خواند.
      final bytes = utf8.encode(jsonEncode(data));
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final response = await req.close().timeout(const Duration(seconds: 15));
    final text = await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 15));
    final body = jsonDecode(text);
    if (response.statusCode == 401) {
      needsLogin = true;
      throw StateError(
        'ورود به رزبری لازم است؛ نام کاربری و رمز پنل را وارد کنید.',
      );
    }
    if (response.statusCode >= 300) {
      throw StateError(body is Map ? '${body['error']}' : 'خطای API رزبری');
    }
    return body;
  }

  Future<List<Map<String, dynamic>>> alertEvents() async {
    if (_base == null || !isConnected) throw StateError('رزبری در دسترس نیست');
    final result = await _request('GET', '/api/alerts/events');
    return (result['events'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  // وضعیت و فرمان دزدگیر فقط از رزبری خوانده و ارسال می‌شود.
  Future<Map<String, dynamic>> motionState() async =>
      Map<String, dynamic>.from(await _request('GET', '/api/motion') as Map);
  Future<Map<String, dynamic>> motionConfigure(String mode, int cooldown) async =>
      Map<String, dynamic>.from(await _request('POST', '/api/motion',
          {'mode': mode, 'cooldown': cooldown}) as Map);
  Future<Map<String, dynamic>> motionReset() async =>
      Map<String, dynamic>.from(await _request('POST', '/api/motion/reset', {}) as Map);
  // تصاویر از آرشیو رزبری خوانده می‌شوند؛ حذف فقط با درخواست صریح کاربر است.
  Future<Map<String, dynamic>> motionMedia(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(await _request('POST', '/api/motion/media', data) as Map);

  Future<List<Map<String, dynamic>>> powerHistory() async {
    // لیست از آرشیو پایدار رایانه خوانده می‌شود؛ آفلاین هم قابل مشاهده است.
    return (await database.readAlerts(moduleId: 'system-power', limit: 500))
        .map(
          (row) => Map<String, dynamic>.from(
            jsonDecode(row['payload'] as String) as Map,
          ),
        )
        .toList();
  }

  Future<void> acknowledgeAlert(String event) async {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(event)) {
      throw const FormatException('شناسهٔ هشدار نامعتبر است');
    }
    if (_base == null || !isConnected) throw StateError('رزبری در دسترس نیست');
    await _request('POST', '/api/alerts/$event/ack', {});
  }

  Future<void> loginAndConnect(
    String host,
    int port,
    String username,
    String password,
  ) async {
    await disconnect();
    _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _base = _address(host, port);
    _token = null;
    final result = await _request('POST', '/api/login', {
      'username': username,
      'password': password,
      'remember': true,
    });
    _token = result['token'] as String;
    needsLogin = false;
    await _session.parent.create(recursive: true);
    // فقط توکن نشست ذخیره می‌شود؛ رمز عبور هرگز نوشته نمی‌شود.
    await _session.writeAsString(
      jsonEncode({'url': _base.toString(), 'token': _token}),
      flush: true,
    );
    await connect(host, port);
  }

  @override
  Future<void> connect(String host, int port) async {
    await disconnect();
    _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _base = _address(host, port);
    _token = null;
    externalBroker = null;
    externalBrokerReceivedAt = null;
    final cachedBroker = await database.getSetting('pi_external_broker:$_base');
    if (cachedBroker != null) {
      try {
        final cached = jsonDecode(cachedBroker) as Map<String, dynamic>;
        final date = DateTime.tryParse(cached['received_at'] as String? ?? '');
        if (date != null) {
          externalBroker = _publicBroker(cached['broker']);
          externalBrokerReceivedAt = date;
        }
      } catch (_) {
        /* کش نامعتبر به‌عنوان تنظیم معتبر نمایش داده نمی‌شود. */
      }
    }
    if (await _session.exists()) {
      final saved = jsonDecode(await _session.readAsString());
      if (saved['url'] == _base.toString()) _token = saved['token'] as String?;
    }
    final auth = await _request('GET', '/api/auth-mode');
    authRequired = auth['required'] != false;
    if (_token == null && authRequired) {
      needsLogin = true;
      throw StateError('نام کاربری و رمز پنل رزبری را وارد کنید.');
    }
    needsLogin = false;
    _consumer = await database.getSetting('archive_consumer');
    if (_consumer == null) {
      _consumer =
          'win-${List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      await database.saveSetting('archive_consumer', _consumer!);
    }
    _active = true;
    _timer = Timer.periodic(syncInterval, (_) {
      unawaited(syncNow());
    });
    await syncNow();
  }

  Future<void> syncNow() {
    if (!_active) return Future.value();
    return _inFlight ??= _synchronize().whenComplete(() => _inFlight = null);
  }

  Future<void> _synchronize() async {
    try {
      final registration = await _request('POST', '/api/archive/register', {
        'consumer': _consumer,
      });
      final stream = registration['stream_id'] as String;
      final through = registration['through'] as int;
      streamId = stream;
      contentLayouts = Map<String, dynamic>.from(
        jsonDecode(await database.getSetting('windows_content:$stream') ?? '{}')
            as Map,
      );
      var cursor = await database.archiveCheckpoint(stream);
      if (cursor > through) {
        throw StateError(
          'شناسه‌های منبع عقب رفته‌اند؛ بررسی بازیابی دیتابیس رزبری لازم است.',
        );
      }
      var added = 0;
      while (_active) {
        final page = await _request(
          'GET',
          '/api/archive/page?consumer=$_consumer&after=$cursor&through=$through&limit=200',
        );
        if (!_active) return;
        if (page['stream_id'] != stream) {
          throw StateError('منبع حین انتقال تغییر کرد');
        }
        final rows = (page['items'] as List)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList();
        final next = page['next_after'] as int;
        if (rows.isNotEmpty && next <= cursor) {
          throw const FormatException('Archive did not advance');
        }
        await database.commitArchivePage(stream, rows, next);
        // ACK تنها بعد از COMMIT SQLite ارسال می‌شود. شکست ACK به معنای از دست رفتن داده نیست.
        await _request('POST', '/api/archive/ack', {
          'consumer': _consumer,
          'stream_id': stream,
          'after': next,
        });
        cursor = next;
        added += rows.length;
        if (rows.length < 200 || cursor >= through) break;
      }
      if (!_active) return;
      await _syncAlerts(stream);
      final catalog = await _request('GET', '/api/catalog') as Map;
      if (catalog['installation'] != stream) {
        throw StateError('منبع تنظیمات بروکر با رزبری متصل یکسان نیست');
      }
      if (catalog['external_broker'] is Map) {
        externalBroker = _publicBroker(catalog['external_broker']);
        externalBrokerReceivedAt = DateTime.now().toUtc();
        await database.saveSetting(
          'pi_external_broker:$_base',
          jsonEncode({
            'broker': externalBroker,
            'received_at': externalBrokerReceivedAt!.toIso8601String(),
          }),
        );
      }
      final modules = await _request('GET', '/api/modules') as List;
      supportsServerUi = modules.every((m) => m['ui'] is Map);
      moduleDefinitions = modules
          .map((m) => Map<String, dynamic>.from(m as Map))
          .where((m) => m['enabled'] == true)
          .toList();
      await database.saveArchiveModules(stream, modules);
      module = null;
      for (final item in modules) {
        if (item['id'] == 'refrigerator') {
          module = Map<String, dynamic>.from(item as Map);
        }
      }
      final latest = module?['latest'];
      if (latest is Map && latest['payload'] is String) {
        reportSnapshot(
          RefrigeratorSnapshot.fromPayload(latest['payload'] as String),
        );
      }
      reportHistory(await loadRecentHistory());
      _connected = true;
      syncError = null;
      reportStatus(
        'متصل به رزبری؛ آرشیو کامپیوتر به‌روز شد ($added رکورد تازه).',
      );
    } catch (error) {
      if (!_active) return;
      _connected = false;
      syncError = '$error';
      if (needsLogin) {
        _timer?.cancel();
        _active = false;
      }
      reportStatus(
        'همگام‌سازی متوقف شد: $error${needsLogin ? '' : '؛ تلاش مجدد خودکار انجام می‌شود.'}',
      );
    }
  }

  @override
  Future<void> syncTabletHistory() => syncNow();

  Future<void> saveContentLayout(String id, Map<String, dynamic> value) async {
    if (streamId == null) throw StateError('منبع مشخص نیست');
    contentLayouts[id] = {
      'field_columns': value['field_columns'],
      'item_order': value['item_order'],
    };
    await database.saveSetting(
      'windows_content:$streamId',
      jsonEncode(contentLayouts),
    );
    reportStatus('چیدمان ذخیره شد');
  }

  Map<String, dynamic> _publicBroker(dynamic raw) {
    if (raw is! Map ||
        raw['version'] != 1 ||
        raw['host'] is! String ||
        !RegExp(r'^[a-zA-Z0-9.:-]{1,253}$').hasMatch(raw['host'] as String) ||
        raw['port'] is! int ||
        (raw['port'] as int) < 1 ||
        (raw['port'] as int) > 65535 ||
        raw['tls'] is! bool ||
        raw['enabled'] is! bool ||
        raw['requires_auth'] is! bool) {
      throw const FormatException('تعریف بروکر خارجی رزبری نامعتبر است');
    }
    return {
      for (final key in [
        'version',
        'host',
        'port',
        'tls',
        'enabled',
        'requires_auth',
      ])
        key: raw[key],
    };
  }

  Future<void> _syncAlerts(String stream) async {
    final info = await _request('POST', '/api/alerts/archive/register', {
      'consumer': _consumer,
    });
    if (info['stream_id'] != stream) throw StateError('منبع هشدار تغییر کرد');
    final through = info['through'] as int;
    var cursor = await database.alertCheckpoint(stream);
    if (cursor > through) {
      throw StateError('شناسهٔ تاریخچهٔ هشدار عقب رفته است');
    }
    while (_active) {
      final page = await _request(
        'GET',
        '/api/alerts/archive/page?consumer=$_consumer&after=$cursor&through=$through&limit=200',
      );
      if (!_active) return;
      if (page['stream_id'] != stream) {
        throw StateError('منبع هشدار حین انتقال تغییر کرد');
      }
      final rows = (page['items'] as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      final next = page['next_after'] as int;
      if (rows.isNotEmpty && next <= cursor) {
        throw const FormatException('Alert cursor did not advance');
      }
      await database.commitAlertPage(stream, rows, next);
      await _request('POST', '/api/alerts/archive/ack', {
        'consumer': _consumer,
        'stream_id': stream,
        'after': next,
      });
      cursor = next;
      if (rows.length < 200 || cursor >= through) break;
    }
  }

  Future<void> updatePolling(int seconds) async {
    if (seconds < 5 || seconds > 86400) {
      throw ArgumentError('بازهٔ مجاز ۵ تا ۸۶۴۰۰ ثانیه است');
    }
    if (!_connected || module == null) {
      throw StateError('ابتدا به رزبری وصل شوید');
    }
    final data = Map<String, dynamic>.from(module!)..['interval'] = seconds;
    module = Map<String, dynamic>.from(
      await _request('PUT', '/api/modules', data) as Map,
    );
  }

  Future<void> saveModuleValues(
    Map<String, dynamic> definition,
    Map<String, dynamic> values,
  ) async {
    if (!_connected) throw StateError('رزبری در دسترس نیست');
    final ui = definition['ui'] as Map;
    await _request('POST', '/api/modules/${definition['id']}/settings', {
      'confirm': true,
      'schema_revision': ui['revision'],
      'values': values,
    });
    reportStatus(
      definition['protocol'] == 'legacy_lights_v1'
          ? 'فرمان به بروکر ارسال شد؛ وضعیت واقعی چراغ تأیید نشده است.'
          : 'مقادیر در صف ارسال قرار گرفت؛ هنوز تأیید دستگاه نیست.',
    );
  }

  // چیدمان فقط در تنظیمات SQLite همین ویندوز است و به رزبری فرستاده نمی‌شود.
  Future<void> _layoutWrite = Future.value();
  Future<Map<String, dynamic>> loadModuleLayouts() async {
    final raw = await database.getSetting('windows_mosaic_v1');
    if (raw == null) return {};
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
  }

  Future<void> saveModuleLayout(Map<String, dynamic> definition) {
    final work = _layoutWrite.then((_) async {
      final layouts = await loadModuleLayouts();
      final value = Map<String, dynamic>.from(
        layouts[definition['id']] as Map? ?? {},
      );
      for (final key in ['order', 'tile_width', 'tile_height']) {
        if (definition.containsKey(key)) value[key] = definition[key];
      }
      layouts[definition['id']] = value;
      await database.saveSetting('windows_mosaic_v1', jsonEncode(layouts));
    });
    _layoutWrite = work.catchError((Object _) {});
    return work;
  }

  @override
  Future<void> requestInfo() async {
    if (!_connected) throw StateError('رزبری در دسترس نیست');
    await _request('POST', '/api/modules/refrigerator/request', {});
    reportStatus('درخواست Info از طریق رزبری در صف قرار گرفت.');
  }

  @override
  Future<void> publishParameters({
    required double temperature,
    required double hysteresis,
  }) async {
    if (!_connected) throw StateError('رزبری در دسترس نیست');
    await _request('POST', '/api/modules/refrigerator/parameters', {
      'temperature': temperature,
      'hysteresis': hysteresis,
      'confirm': true,
    });
    reportStatus(
      'تنظیمات از طریق رزبری در صف قرار گرفت؛ هنوز تأیید دستگاه نیست.',
    );
  }

  @override
  Future<void> disconnect() async {
    _active = _connected = false;
    _timer?.cancel();
    _timer = null;
    _http.close(force: true);
    await _inFlight;
  }
}
