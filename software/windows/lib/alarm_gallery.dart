import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'archive/persian_date.dart';

/// تصاویر اصلی بدون تغییر کیفیت دریافت می‌شوند؛ حذف فقط پس از تأیید انجام می‌شود.
class AlarmGallery extends StatefulWidget {
  const AlarmGallery({super.key, required this.request, this.original, this.siteArchive = false});
  final Future<Uint8List> Function(String)? original;
  final bool siteArchive;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) request;
  @override
  State<AlarmGallery> createState() => _AlarmGalleryState();
}

class _AlarmGalleryState extends State<AlarmGallery> {
  final items = <Map<String, dynamic>>[];
  final thumbnails = <String, Future<Uint8List?>>{};
  Future<void> _tail = Future.value();
  bool loading = false, more = true;
  String? error;

  // درخواست‌های متوالی با محدودیت نرخ کانال امن رزبری سازگار می‌مانند.
  Future<Map<String, dynamic>> send(Map<String, dynamic> data) {
    final work = _tail.then((_) => widget.request(data));
    _tail = work.then<void>((_) {}, onError: (Object _) {}).then(
      (_) => widget.siteArchive ? Future<void>.value() :
        Future<void>.delayed(const Duration(milliseconds: 750)));
    return work;
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool reset = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
      if (reset) { items.clear(); thumbnails.clear(); more = true; }
    });
    try {
      final result = await send({'action': 'images', 'offset': items.length});
      final page = (result['images'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (mounted) setState(() { items.addAll(page); more = page.length == 20; });
    } catch (_) {
      if (mounted) setState(() => error = 'دریافت تصاویر ناموفق بود');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<Uint8List?> thumbnail(String id) async {
    if (widget.siteArchive) return null;
    try {
      final result = await send({'action': 'thumbnail', 'id': id});
      final data = result['data'];
      return data is String ? base64Decode(data) : null;
    } catch (_) { return null; }
  }

  Future<Uint8List> fullImage(String id) async {
    if (widget.original case final original?) return original(id);
    final bytes = BytesBuilder();
    int total = 1;
    while (bytes.length < total) {
      final part = await send({'action': 'image', 'id': id, 'offset': bytes.length});
      total = part['total'] as int;
      final chunk = base64Decode(part['data'] as String);
      if (total <= 0 || total > 500000 || part['offset'] != bytes.length ||
          chunk.isEmpty || bytes.length + chunk.length > total) {
        throw const FormatException('تصویر نامعتبر است');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  Future<String?> save(Uint8List bytes, String id) async {
    final name = 'homa-alarm-' + id + '.jpg';
    if (Platform.isAndroid) {
      return const MethodChannel('homa/photos').invokeMethod<String>('save',
        {'bytes': bytes, 'name': name});
    }
    if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home == null) throw StateError('مسیر کاربر پیدا نشد');
      final dir = Directory(home + r'\Downloads\Homa');
      await dir.create(recursive: true);
      // فایل موجود بازنویسی نمی‌شود.
      var file = File(dir.path + Platform.pathSeparator + name);
      int suffix = 1;
      while (await file.exists()) {
        file = File(dir.path + Platform.pathSeparator + 'homa-alarm-' + id + '-' + (suffix++).toString() + '.jpg');
      }
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    }
    throw UnsupportedError('ذخیره در این پلتفرم پشتیبانی نمی‌شود');
  }

  Future<void> open(String id) async {
    await showDialog<void>(context: context, builder: (_) => _PhotoDialog(
      image: fullImage(id), save: (bytes) => save(bytes, id),
      delete: () => send({'action': 'delete_image', 'id': id}),
      siteArchive: widget.siteArchive,
    ));
    if (mounted) await load(reset: true);
  }

  String dateLabel(num stamp) {
    final d = PersianDate.tehran(DateTime.fromMillisecondsSinceEpoch((stamp * 1000).round()));
    String pad(int n) => n.toString().padLeft(2, '0');
    return PersianDate.format(d) +
      '  ' + pad(d.hour) + ':' + pad(d.minute) + ':' + pad(d.second);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.siteArchive ? 'آرشیو الکنو' : 'تصاویر دزدگیر'), actions: [
      IconButton(tooltip: 'بازخوانی', onPressed: loading ? null : () => load(reset: true),
        icon: const Icon(Icons.refresh)),
    ]),
    body: ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length + 1,
      itemBuilder: (context, index) {
        if (index == items.length) {
          if (loading) return const Center(child: CircularProgressIndicator());
          if (error != null) return TextButton(onPressed: () => load(), child: Text(error! + ' · تلاش مجدد'));
          if (more) return TextButton(onPressed: () => load(), child: const Text('تصاویر بیشتر'));
          if (items.isEmpty) return const Center(child: Text('تصویری موجود نیست'));
          return const SizedBox.shrink();
        }
        final item = items[index], id = item['id'] as String;
        return Card(child: ListTile(
          leading: SizedBox(width: 76, height: 54, child: FutureBuilder<Uint8List?>(
            future: thumbnails.putIfAbsent(id, () => thumbnail(id)),
            builder: (_, snap) => snap.data == null ? const Icon(Icons.photo_outlined) :
              Image.memory(snap.data!, fit: BoxFit.cover),
          )),
          title: Text(dateLabel(item['ts'] as num), textDirection: TextDirection.ltr),
          onTap: () => open(id),
        ));
      },
    ),
  );
}

class _PhotoDialog extends StatefulWidget {
  const _PhotoDialog({required this.image, required this.save, required this.delete, required this.siteArchive});
  final bool siteArchive;
  final Future<Uint8List> image;
  final Future<String?> Function(Uint8List) save;
  final Future<Map<String, dynamic>> Function() delete;
  @override
  State<_PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<_PhotoDialog> {
  bool busy = false;
  String? message;
  Future<void> save(Uint8List bytes) async {
    setState(() => busy = true);
    try {
      final path = await widget.save(bytes);
      if (mounted) setState(() => message = path == null ? 'ذخیره لغو شد' : 'ذخیره شد: ' + path);
    } catch (_) {
      if (mounted) setState(() => message = 'ذخیرهٔ تصویر ناموفق بود');
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> delete() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('حذف تصویر؟'),
      content: Text(widget.siteArchive ? 'این تصویر از آرشیو سایت الکنو حذف می‌شود.' :
        'این تصویر از آرشیو رزبری حذف می‌شود.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لغو')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      final result = await widget.delete();
      if (result['ok'] != true) throw StateError('حذف ناموفق');
      if (mounted) Navigator.of(this.context).pop();
    } catch (_) {
      if (mounted) setState(() => message = 'حذف تصویر تأیید نشد؛ فهرست را بازخوانی کنید');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 800),
      child: FutureBuilder<Uint8List>(
        future: widget.image,
        builder: (_, snap) => Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: snap.hasError ? const Text('دریافت تصویر ناموفق بود') :
            !snap.hasData ? const Center(child: CircularProgressIndicator()) :
            InteractiveViewer(maxScale: 5, child: Image.memory(snap.data!, fit: BoxFit.contain))),
          if (message != null) Padding(padding: const EdgeInsets.all(8), child: Text(message!)),
          Wrap(alignment: WrapAlignment.center, children: [
            TextButton(onPressed: busy || !snap.hasData ? null : () => save(snap.data!),
              child: const Text('ذخیره')),
            TextButton(onPressed: busy ? null : delete, child: const Text('حذف')),
            TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('بستن')),
          ]),
        ]),
      ),
    ),
  );
}

