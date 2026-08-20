// lib/features/drawing/models/stroke.dart
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'drawing_point.dart';
import 'drawing_tool.dart';

/// A single continuous stroke on the canvas.
///
/// A stroke has two life-cycle phases:
///
/// 1. **Active** — created by [Stroke.begin] with a private, growable
///    [points] list. The controller appends captured samples to it in place
///    while the pointer is down, which keeps appends O(1) and preserves
///    60 FPS during fast gestures. [append] grows [path] incrementally too,
///    so the active layer repaints the updated geometry without ever
///    rebuilding it from the raw samples.
/// 2. **Committed** — once the pointer lifts, [freeze] returns a new stroke
///    whose points are an unmodifiable snapshot and whose path is sealed
///    with its final tail segment. Committed strokes live in the immutable
///    [DrawingState.finishedStrokes] and are never mutated again.
///
/// This dual design is what lets the active layer repaint every sample while
/// the finished layer only repaints once per committed stroke.
@immutable
class Stroke {
  const Stroke._({
    required this.id,
    required this.tool,
    required this.color,
    required this.width,
    required this.points,
    required this.path,
    this.isComplete = false,
  });

  /// Starts a new active stroke.
  ///
  /// [color] and [width] are captured at stroke start so that changing the
  /// tool settings mid-gesture never affects an already-begun stroke. The
  /// stroke's [path] is empty until samples arrive via [append].
  factory Stroke.begin({
    required String id,
    required DrawingTool tool,
    required Color color,
    required double width,
  }) {
    return Stroke._(
      id: id,
      tool: tool,
      color: color,
      width: width,
      points: <DrawingPoint>[],
      path: Path(),
    );
  }

  /// Stable identifier, unique per drawing session.
  final String id;

  /// The tool this stroke was drawn with.
  final DrawingTool tool;

  /// The color this stroke was drawn with.
  final Color color;

  /// Stroke width in logical pixels, captured at stroke start.
  final double width;

  /// The rendered stroke width: the selected [width] scaled by the
  /// drawing [tool]'s [DrawingTool.widthMultiplier]. A brush lays down
  /// 1.5× and a highlighter 3× the width the user picked; the pen always
  /// draws at exactly the selected width.
  double get effectiveWidth => width * tool.widthMultiplier;

  /// Captured samples in draw order.
  ///
  /// Growable while active (mutated by [append]) and unmodifiable once
  /// [freeze] has been called.
  final List<DrawingPoint> points;

  /// The stroke's smoothed geometry, maintained incrementally by [append].
  ///
  /// Uses the classic midpoint quadratic Bézier technique: each sample
  /// becomes the control point of a quadratic segment whose anchors sit on
  /// the midpoints between consecutive samples, producing a continuous,
  /// smooth line through every captured point. Because an appended sample
  /// never changes the segments that came before it, the path grows with one
  /// O(1) `quadraticBezierTo` per sample and is never rebuilt from scratch.
  ///
  /// While the stroke is active the path ends on the midpoint of the last
  /// two samples — its tip trails the pointer by a fraction of a sample
  /// interval. [freeze] seals the final straight segment onto the last
  /// sample (two-sample strokes become a plain straight line, matching the
  /// renderer contract). Single-sample strokes hold only the initial
  /// `moveTo`; painters render those as dots.
  final Path path;

  /// True once the stroke has been committed to [DrawingState].
  final bool isComplete;

  /// Number of captured samples.
  int get pointCount => points.length;

  /// First sample, or null for an empty stroke.
  Offset? get start => points.isEmpty ? null : points.first.offset;

  /// Last sample, or null for an empty stroke.
  Offset? get end => points.isEmpty ? null : points.last.offset;

  /// Appends a captured [point], growing [path] incrementally.
  ///
  /// Only valid while the stroke is active; the path must never be mutated
  /// once the stroke has been committed.
  ///
  /// Path growth follows the midpoint quadratic scheme:
  ///
  /// * 1 sample  → `moveTo` the sample (painters render it as a dot).
  /// * 2 samples → nothing is drawn yet; the straight segment is deferred so
  ///   a line only appears if the stroke actually ends here (two points have
  ///   no interior midpoint to curve through, so a `lineTo` is correct).
  /// * 3+ samples → a quadratic from the previous sample (control point) to
  ///   the midpoint between it and the new sample (anchor).
  void append(DrawingPoint point) {
    points.add(point);
    final n = points.length;
    if (n == 1) {
      path.moveTo(point.offset.dx, point.offset.dy);
    } else if (n >= 3) {
      final control = points[n - 2].offset;
      final anchor = (control + points[n - 1].offset) / 2;
      path.quadraticBezierTo(control.dx, control.dy, anchor.dx, anchor.dy);
    }
  }

  /// Returns a committed copy of this stroke.
  ///
  /// The returned stroke shares [id], [tool], [color] and [width] but holds
  /// an unmodifiable snapshot of the captured points, marking the stroke as
  /// [isComplete]. The original active stroke must no longer be used.
  ///
  /// The path's deferred tail segment is sealed here: two-sample strokes
  /// become a straight line between their samples and longer strokes receive
  /// the final `lineTo` onto their last sample.
  Stroke freeze() {
    final n = points.length;
    if (n == 2) {
      path.lineTo(points[1].offset.dx, points[1].offset.dy);
    } else if (n >= 3) {
      path.lineTo(points[n - 1].offset.dx, points[n - 1].offset.dy);
    }
    return Stroke._(
      id: id,
      tool: tool,
      color: color,
      width: width,
      points: List<DrawingPoint>.unmodifiable(points),
      path: path,
      isComplete: true,
    );
  }
}
