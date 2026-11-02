import 'package:flutter/material.dart';

import 'ui.dart';

/// بلوک‌های موزاییکی: کشیدن از دستگیره و تغییر اندازه از گوشه؛ ذخیره فقط پس از رهاکردن موس.
class MosaicBoard extends StatefulWidget {
  const MosaicBoard({
    super.key,
    required this.modules,
    required this.builder,
    required this.save,
    this.load,
  });
  final List<Map<String, dynamic>> modules;
  final Widget Function(Map<String, dynamic>) builder;
  final Future<void> Function(Map<String, dynamic>) save;
  final Future<Map<String, dynamic>> Function()? load;
  @override
  State<MosaicBoard> createState() => _MosaicBoardState();
}

class _MosaicBoardState extends State<MosaicBoard> {
  String? draggingId;
  final drafts = <String, Map<String, dynamic>>{};
  @override
  void initState() {
    super.initState();
    if (widget.load != null) {
      widget.load!()
          .then((data) {
            if (!mounted) return;
            setState(() {
              for (final entry in data.entries) {
                if (entry.value is Map) {
                  drafts.putIfAbsent(
                    entry.key,
                    () => Map<String, dynamic>.from(entry.value),
                  );
                }
              }
            });
          })
          .catchError((Object error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('خواندن چیدمان محلی ناموفق: $error')),
              );
            }
          });
    }
  }

  Map<String, dynamic> model(Map<String, dynamic> m) => {
    ...(Map<String, dynamic>.from(m)
      ..remove('tile_width')
      ..remove('tile_height')),
    'order': widget.modules.indexWhere((item) => item['id'] == m['id']),
    ...?drafts[m['id']],
  };
  Future<void> persist(Map<String, dynamic> m) async {
    try {
      await widget.save(m);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('ذخیرهٔ چیدمان ناموفق: $e')));
      }
    }
  }

  void reorder(String source, String target) {
    final list = widget.modules.map(model).toList()
      ..sort(
        (a, b) => (a['order'] as num? ?? 0).compareTo(b['order'] as num? ?? 0),
      );
    final from = list.indexWhere((m) => m['id'] == source),
        to = list.indexWhere((m) => m['id'] == target);
    if (from < 0 || to < 0 || from == to) return;
    list.insert(to, list.removeAt(from));
    setState(() {
      for (var i = 0; i < list.length; i++) {
        drafts[list[i]['id']] = {...?drafts[list[i]['id']], 'order': i};
      }
    });
    // درخواست‌ها ترتیبی‌اند تا جابه‌جایی و تغییر اندازه روی هم نوشته نشوند.
    () async {
      for (final m in list) {
        await persist(model(m));
      }
    }();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final items = widget.modules.map(model).toList()
        ..sort(
          (a, b) =>
              (a['order'] as num? ?? 0).compareTo(b['order'] as num? ?? 0),
        );
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final m in items)
            Builder(
              builder: (context) {
                final id = m['id'] as String;
                final defaultWidth = constraints.maxWidth >= 400
                    ? ((constraints.maxWidth - 16) / 2).clamp(160.0, 260.0)
                    : constraints.maxWidth;
                // کارت گوشی اندازهٔ واکنش‌گرا دارد؛ ابعاد دستی قدیمی نادیده گرفته می‌شوند.
                final width = defaultWidth.clamp(
                  160.0,
                  constraints.maxWidth < 160 ? 160.0 : constraints.maxWidth,
                );
                return DragTarget<String>(
                  onWillAcceptWithDetails: (details) => details.data != id,
                  onAcceptWithDetails: (details) => reorder(details.data, id),
                  builder: (context, candidates, rejected) => SizedBox(
                    key: ValueKey('tile-$id'),
                    width: width,
                    child: Stack(
                      children: [
                        Opacity(
                          opacity: draggingId == id ? .22 : 1,
                          child: Glass(
                            padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
                            child: Column(
                              // ارتفاع تابع محتواست؛ پایین کارت فضای ثابت و خالی نمی‌ماند.
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                LongPressDraggable<String>(
                                  data: id,
                                  onDragStarted: () =>
                                      setState(() => draggingId = id),
                                  onDragEnd: (_) =>
                                      setState(() => draggingId = null),
                                  feedback: Material(
                                    color: Colors.transparent,
                                    elevation: 18,
                                    shadowColor: Colors.black87,
                                    borderRadius: BorderRadius.circular(22),
                                    child: SizedBox(
                                      width: width,
                                      child: Glass(
                                        padding: const EdgeInsets.fromLTRB(
                                          20,
                                          2,
                                          20,
                                          20,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const _DragGrip(),
                                            widget.builder(m),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: _DragGrip(key: ValueKey('drag-$id')),
                                ),
                                widget.builder(m),
                              ],
                            ),
                          ),
                        ),
                        // خط نشانگر با جای واقعی درج کارت هماهنگ است.
                        if (candidates.isNotEmpty)
                          Positioned(
                            left: 4,
                            right: 4,
                            top:
                                items.indexWhere(
                                      (item) => item['id'] == draggingId,
                                    ) <
                                    items.indexOf(m)
                                ? null
                                : 0,
                            bottom:
                                items.indexWhere(
                                      (item) => item['id'] == draggingId,
                                    ) <
                                    items.indexOf(m)
                                ? 0
                                : null,
                            child: Container(
                              key: ValueKey('drop-line-$id'),
                              height: 4,
                              decoration: BoxDecoration(
                                color: const Color(0xff60e0cd),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );
}

// دستگیرهٔ نقطه‌ای هم‌ظاهر با ویندوز، با ناحیهٔ لمس مناسب انگشت.
class _DragGrip extends StatelessWidget {
  const _DragGrip({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 32,
    width: 80,
    child: CustomPaint(painter: _GripDots()),
  );
}

class _GripDots extends CustomPainter {
  const _GripDots();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xff86b5bb);
    for (var row = 0; row < 2; row++) {
      for (var col = 0; col < 6; col++) {
        canvas.drawCircle(
          Offset(size.width / 2 - 20 + col * 8, 6 + row * 7),
          1.6,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
