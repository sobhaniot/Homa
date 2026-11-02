import 'package:flutter/material.dart';

import 'glass_card.dart';
import 'compact_board.dart';
import 'alignment_guides.dart';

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
  final drafts = <String, Map<String, dynamic>>{};
  final tileKeys = <String, GlobalKey>{};
  final boardKey = GlobalKey();
  final dragSnap = ValueNotifier(Offset.zero);
  Offset dragAnchor = Offset.zero;
  Rect? dragRect, resizeRect;
  String? resizingId;
  Rect? tileRect(String? id) {
    final box = tileKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
  }

  Iterable<Rect> otherRects(String? id) sync* {
    for (final module in widget.modules) {
      if (module['id'] == id) continue;
      final rect = tileRect(module['id']);
      if (rect != null) yield rect;
    }
  }

  @override
  void dispose() {
    dragSnap.dispose();
    super.dispose();
  }

  String? draggingId;
  Offset? resizeOrigin;
  Size? resizeSize;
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
      return CustomPaint(
        key: boardKey,
        foregroundPainter: draggingId != null || resizingId != null
            ? AlignmentGuides(
                boardKey: boardKey,
                source: () =>
                    draggingId != null ? dragRect : tileRect(resizingId),
                targets: () => otherRects(draggingId ?? resizingId),
              )
            : null,
        child: CompactBoard(
          children: [
            for (final m in items)
              Builder(
                builder: (context) {
                  final id = m['id'] as String;
                  final defaultWidth = constraints.maxWidth >= 720
                      ? ((constraints.maxWidth - 16) / 2).clamp(340.0, 560.0)
                      : constraints.maxWidth;
                  final width =
                      ((m['tile_width'] as num?)?.toDouble() ?? defaultWidth)
                          .clamp(
                            320.0,
                            constraints.maxWidth < 320
                                ? 320.0
                                : constraints.maxWidth,
                          );
                  final height =
                      ((m['tile_height'] as num?)?.toDouble() ??
                              (m['protocol'] == 'legacy_lights_v1'
                                  ? 430
                                  : m['protocol'] == 'legacy_air_v1'
                                  ? 1160
                                  : 960))
                          .clamp(320.0, 1800.0);
                  return DragTarget<String>(
                    onWillAcceptWithDetails: (details) => details.data != id,
                    onAcceptWithDetails: (details) => reorder(details.data, id),
                    builder: (context, candidates, rejected) => SizedBox(
                      key: ValueKey('tile-$id'),
                      width: width,
                      height: height,
                      child: Stack(
                        key: tileKeys.putIfAbsent(id, GlobalKey.new),
                        children: [
                          Opacity(
                            opacity: draggingId == id ? .22 : 1,
                            child: HomaGlassCard(
                              child: Column(
                                children: [
                                  Draggable<String>(
                                    data: id,
                                    // مبدأ تصویرِ کشیدن کل کارت است، نه دستگیرهٔ کوچک داخل آن.
                                    // بنابراین نقطهٔ گرفته‌شده دقیقاً زیر موس باقی می‌ماند.
                                    dragAnchorStrategy: (_, _, position) {
                                      final box =
                                          tileKeys[id]!.currentContext!
                                                  .findRenderObject()!
                                              as RenderBox;
                                      dragAnchor = box.globalToLocal(position);
                                      return dragAnchor;
                                    },
                                    onDragStarted: () =>
                                        setState(() => draggingId = id),
                                    onDragUpdate: (details) {
                                      final raw =
                                          (details.globalPosition -
                                              dragAnchor) &
                                          Size(width, height);
                                      final snap = snapTranslation(
                                        raw,
                                        otherRects(id),
                                      );
                                      dragSnap.value = snap;
                                      setState(
                                        () => dragRect = raw.shift(snap),
                                      );
                                    },
                                    onDragEnd: (_) => setState(() {
                                      draggingId = null;
                                      dragRect = null;
                                      dragSnap.value = Offset.zero;
                                    }),
                                    // تصویر کامل کارت با سایه، حس بلندشدن از سطح را ایجاد می‌کند.
                                    feedback: Directionality(
                                      textDirection: Directionality.of(context),
                                      child: ValueListenableBuilder<Offset>(
                                        valueListenable: dragSnap,
                                        builder: (context, offset, child) =>
                                            Transform.translate(
                                              offset: offset,
                                              child: child,
                                            ),
                                        child: Material(
                                          color: Colors.transparent,
                                          elevation: 18,
                                          shadowColor: Colors.black87,
                                          borderRadius: BorderRadius.circular(
                                            22,
                                          ),
                                          child: SizedBox(
                                            width: width,
                                            height: height,
                                            child: HomaGlassCard(
                                              child: Column(
                                                children: [
                                                  _DragGrip(
                                                    key: ValueKey(
                                                      'feedback-grip-$id',
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child:
                                                        SingleChildScrollView(
                                                          child: widget.builder(
                                                            m,
                                                          ),
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.grab,
                                      child: Tooltip(
                                        message: 'جابه‌جایی کارت',
                                        child: _DragGrip(
                                          key: ValueKey('drag-$id'),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: widget.builder(m),
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.bottomLeft,
                                    child: GestureDetector(
                                      key: ValueKey('resize-$id'),
                                      behavior: HitTestBehavior.opaque,
                                      // فاصله از نقطهٔ آغاز موس، مستقل از بازسازی ویجت و جابه‌جایی قاب است.
                                      onPanDown: (details) {
                                        setState(() => resizingId = id);
                                        resizeRect = tileRect(id);
                                        resizeOrigin = details.globalPosition;
                                        resizeSize = Size(
                                          width.toDouble(),
                                          height.toDouble(),
                                        );
                                      },
                                      onPanUpdate: (details) => setState(() {
                                        final delta =
                                            details.globalPosition -
                                            resizeOrigin!;
                                        final targets = otherRects(id).toList();
                                        final snappedWidth = snapCoordinate(
                                          resizeSize!.width - delta.dx,
                                          [
                                            for (final rect in targets) ...[
                                              resizeRect!.right - rect.left,
                                              resizeRect!.right - rect.right,
                                            ],
                                          ],
                                        );
                                        final snappedHeight = snapCoordinate(
                                          resizeSize!.height + delta.dy,
                                          [
                                            for (final rect in targets) ...[
                                              rect.top - resizeRect!.top,
                                              rect.bottom - resizeRect!.top,
                                            ],
                                          ],
                                        );
                                        drafts[id] = {
                                          ...?drafts[id],
                                          'tile_width': snappedWidth
                                              .clamp(
                                                320.0,
                                                constraints.maxWidth < 320
                                                    ? 320.0
                                                    : constraints.maxWidth,
                                              )
                                              .round(),
                                          'tile_height': snappedHeight
                                              .clamp(320.0, 1800.0)
                                              .round(),
                                        };
                                      }),
                                      onPanEnd: (_) {
                                        setState(() => resizingId = null);
                                        persist(model(m));
                                      },
                                      onPanCancel: () =>
                                          setState(() => resizingId = null),
                                      child: MouseRegion(
                                        cursor: SystemMouseCursors
                                            .resizeUpRightDownLeft,
                                        child: const Tooltip(
                                          message: 'تغییر اندازه',
                                          child: SizedBox(
                                            width: 30,
                                            height: 30,
                                            child: CustomPaint(
                                              painter: _ResizeDots(),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // خط محل درج با همان ترتیب واقعیِ ذخیره‌شده تطبیق دارد.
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
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x8860e0cd),
                                      blurRadius: 8,
                                    ),
                                  ],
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
        ),
      );
    },
  );
}

// دستگیره‌ها با نقاشی ساده رسم می‌شوند؛ نیازی به متن یا آیکون نامتناسب نیست.
class _DragGrip extends StatelessWidget {
  const _DragGrip({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 28,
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
          Offset(size.width / 2 - 20 + col * 8, 10 + row * 7),
          1.6,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ResizeDots extends CustomPainter {
  const _ResizeDots();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xff86b5bb);
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3 - row; col++) {
        canvas.drawCircle(
          Offset(6 + col * 6, size.height - 6 - row * 6),
          1.6,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
