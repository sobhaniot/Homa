import 'package:flutter/material.dart';

/// چسبندگی کوتاه است؛ حرکت بیش از ۸ پیکسل آزادانه از لبه جدا می‌شود.
double snapCoordinate(
  double value,
  Iterable<double> targets, {
  double distance = 8,
}) {
  var result = value;
  var nearest = distance + .001;
  for (final target in targets) {
    final delta = (target - value).abs();
    if (delta <= distance && delta < nearest) {
      result = target;
      nearest = delta;
    }
  }
  return result;
}

Offset snapTranslation(Rect source, Iterable<Rect> targets) {
  final xs = <double>[], ys = <double>[];
  for (final target in targets) {
    for (final x in [target.left, target.right]) {
      xs.addAll([x - source.left, x - source.right]);
    }
    for (final y in [target.top, target.bottom]) {
      ys.addAll([y - source.top, y - source.bottom]);
    }
  }
  return Offset(snapCoordinate(0, xs), snapCoordinate(0, ys));
}

/// مختصات پس از چیدمان خوانده می‌شوند تا راهنما با تغییر اندازه و بسته‌بندی جابه‌جا نشود.
class AlignmentGuides extends CustomPainter {
  AlignmentGuides({
    required this.boardKey,
    required this.source,
    required this.targets,
  });
  final GlobalKey boardKey;
  final Rect? Function() source;
  final Iterable<Rect> Function() targets;
  @override
  void paint(Canvas canvas, Size size) {
    final box = boardKey.currentContext?.findRenderObject() as RenderBox?;
    final active = source();
    if (box == null || active == null) return;
    final origin = box.localToGlobal(Offset.zero);
    final paint = Paint()
      ..color = const Color(0xff60e0cd)
      ..strokeWidth = 1;
    final xs = <double>{}, ys = <double>{};
    for (final target in targets()) {
      for (final x in [active.left, active.right]) {
        if ([target.left, target.right].any((edge) => (edge - x).abs() <= 1)) {
          xs.add(x - origin.dx);
        }
      }
      for (final y in [active.top, active.bottom]) {
        if ([target.top, target.bottom].any((edge) => (edge - y).abs() <= 1)) {
          ys.add(y - origin.dy);
        }
      }
    }
    for (final x in xs) {
      for (var y = 0.0; y < size.height; y += 10) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, (y + 5).clamp(0, size.height)),
          paint,
        );
      }
    }
    for (final y in ys) {
      for (var x = 0.0; x < size.width; x += 10) {
        canvas.drawLine(
          Offset(x, y),
          Offset((x + 5).clamp(0, size.width), y),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant AlignmentGuides oldDelegate) => true;
}
