import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays [children] out in two columns of equal width. Each child keeps its
/// own height and goes under the column that is shorter so far, so a tall
/// card never leaves a gap beside it.
class TwoColumnMasonry extends MultiChildRenderObjectWidget {
  const TwoColumnMasonry({super.key, this.spacing = 12, super.children});

  /// Gap between the columns and between cards in a column.
  final double spacing;

  @override
  RenderTwoColumnMasonry createRenderObject(BuildContext context) =>
      RenderTwoColumnMasonry(spacing: spacing);

  @override
  void updateRenderObject(BuildContext context, RenderTwoColumnMasonry renderObject) {
    renderObject.spacing = spacing;
  }
}

class _MasonryParentData extends ContainerBoxParentData<RenderBox> {}

class RenderTwoColumnMasonry extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MasonryParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MasonryParentData> {
  RenderTwoColumnMasonry({required double spacing}) : _spacing = spacing;

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MasonryParentData) child.parentData = _MasonryParentData();
  }

  /// Places the children for [width] and returns the total height. With
  /// [place], children are laid out and moved; otherwise only measured.
  double _arrange(double width, {required bool place}) {
    final columnWidth = math.max(0.0, (width - spacing) / 2);
    final bottoms = [0.0, 0.0];
    final used = [false, false];
    var child = firstChild;
    while (child != null) {
      final column = bottoms[0] <= bottoms[1] ? 0 : 1;
      final top = used[column] ? bottoms[column] + spacing : 0.0;
      final constraints = BoxConstraints.tightFor(width: columnWidth);
      final double height;
      if (place) {
        child.layout(constraints, parentUsesSize: true);
        height = child.size.height;
        (child.parentData! as _MasonryParentData).offset =
            Offset(column * (columnWidth + spacing), top);
      } else {
        height = child.getDryLayout(constraints).height;
      }
      bottoms[column] = top + height;
      used[column] = true;
      child = childAfter(child);
    }
    return math.max(bottoms[0], bottoms[1]);
  }

  @override
  void performLayout() {
    final height = _arrange(constraints.maxWidth, place: true);
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final height = _arrange(constraints.maxWidth, place: false);
    return constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _arrange(width, place: false);

  @override
  double computeMaxIntrinsicHeight(double width) => _arrange(width, place: false);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
