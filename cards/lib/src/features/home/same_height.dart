import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// [children] in a row, each [width] wide and [gap] apart, all as tall as
/// the tallest: two banners that line up whatever their words wrap to (a
/// larger text size, a longer language). A fixed height either wasted room
/// or cut a banner's words off; an intrinsic height is not offered by the
/// banners, which lay out by their own width.
///
/// In a right-to-left page the first child stands on the right.
class SameHeight extends MultiChildRenderObjectWidget {
  const SameHeight({
    super.key,
    required this.width,
    required this.gap,
    required super.children,
  });

  final double width;
  final double gap;

  @override
  RenderSameHeight createRenderObject(BuildContext context) => RenderSameHeight(
    width: width,
    gap: gap,
    textDirection: Directionality.of(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderSameHeight renderObject) {
    renderObject
      ..width = width
      ..gap = gap
      ..textDirection = Directionality.of(context);
  }
}

class _SameHeightData extends ContainerBoxParentData<RenderBox> {}

// Private fields with setters that relayout; a formal cannot name them.
// ignore_for_file: prefer_initializing_formals
class RenderSameHeight extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SameHeightData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SameHeightData> {
  RenderSameHeight({
    required double width,
    required double gap,
    required TextDirection textDirection,
  }) : _width = width,
       _gap = gap,
       _textDirection = textDirection;

  double _width;
  set width(double value) {
    if (value != _width) {
      _width = value;
      markNeedsLayout();
    }
  }

  double _gap;
  set gap(double value) {
    if (value != _gap) {
      _gap = value;
      markNeedsLayout();
    }
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value != _textDirection) {
      _textDirection = value;
      markNeedsLayout();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SameHeightData) {
      child.parentData = _SameHeightData();
    }
  }

  @override
  void performLayout() {
    // Each at its own height first, to find the tallest; then all at that.
    var height = 0.0;
    var child = firstChild;
    while (child != null) {
      child.layout(
        BoxConstraints.tightFor(width: _width),
        parentUsesSize: true,
      );
      height = math.max(height, child.size.height);
      child = childAfter(child);
    }
    final total = childCount * _width + math.max(0, childCount - 1) * _gap;
    var x = 0.0;
    child = firstChild;
    while (child != null) {
      child.layout(BoxConstraints.tightFor(width: _width, height: height));
      (child.parentData! as _SameHeightData).offset = Offset(
        _textDirection == TextDirection.rtl ? total - x - _width : x,
        0,
      );
      x += _width + _gap;
      child = childAfter(child);
    }
    size = constraints.constrain(Size(total, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
