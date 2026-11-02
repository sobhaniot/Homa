import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// چیدمان فشرده: هر کارت در بالاترین فضای آزادِ مناسب قرار می‌گیرد، نه در ردیف ثابت.
class CompactBoard extends MultiChildRenderObjectWidget {
  const CompactBoard({super.key, required super.children});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _CompactRender(Directionality.of(context));
  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _CompactRender).direction = Directionality.of(context);
  }
}

class _CompactParentData extends ContainerBoxParentData<RenderBox> {}

class _CompactRender extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CompactParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CompactParentData> {
  _CompactRender(this._direction);
  TextDirection _direction;
  set direction(TextDirection value) {
    if (_direction == value) return;
    _direction = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CompactParentData) {
      child.parentData = _CompactParentData();
    }
  }

  @override
  void performLayout() {
    const gap = 16.0;
    final width = constraints.maxWidth;
    final placed = <Rect>[];
    var bottom = 0.0;
    var child = firstChild;
    while (child != null) {
      child.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
      final ys = <double>{
        0,
        for (final rect in placed) rect.bottom + gap,
      }.toList()..sort();
      final xs = <double>{
        0,
        for (final rect in placed) rect.right + gap,
      }.toList()..sort();
      Rect? location;
      for (final y in ys) {
        for (final x in xs) {
          if (x + child.size.width > width + .01) continue;
          final candidate = Offset(x, y) & child.size;
          if (placed.every(
            (rect) => !candidate.overlaps(rect.inflate(gap - .01)),
          )) {
            location = candidate;
            break;
          }
        }
        if (location != null) break;
      }
      location ??= Offset(0, bottom + gap) & child.size;
      final data = child.parentData! as _CompactParentData;
      data.offset = Offset(
        _direction == TextDirection.rtl
            ? width - location.right
            : location.left,
        location.top,
      );
      placed.add(location);
      if (location.bottom > bottom) bottom = location.bottom;
      child = data.nextSibling;
    }
    size = constraints.constrain(Size(width, bottom));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
