// lib/features/drawing/painters/stroke_painter.dart
import 'dart:ui';

import '../models/drawing_tool.dart';
import '../models/stroke.dart';

/// Shared paint construction and stroke rendering for both canvas layers.
///
/// Keeping the rendering rules in one place guarantees that the finished
/// layer and the active layer draw an identical line for the same stroke,
/// with zero duplicated paint configuration.
abstract final class StrokePainter {
  /// Builds a [Paint] configured from [stroke]'s capture-time settings.
  ///
  /// Every rendering property — stroke width, stroke cap, blend mode and the
  /// tool's opacity multiplier — comes from the stroke itself, so a stroke
  /// always renders exactly as it was drawn, regardless of later tool
  /// changes. The width is the tool-scaled [Stroke.effectiveWidth].
  ///
  /// Eraser strokes never use their captured ink: they paint over the canvas
  /// with [paperColor] — the live paper surface — so clearing is a plain
  /// opaque `srcOver` fill that is identical on the canvas and in exports.
  static Paint buildPaint(Stroke stroke, {required Color paperColor}) {
    return Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = stroke.tool.strokeCap
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke.effectiveWidth
      ..blendMode = stroke.tool.blendMode
      // Eraser: the paper color itself, fully opaque. Everything else:
      // multiply the stroke's base alpha by the tool's opacity so
      // highlighter and brush strokes render translucent without altering
      // the chosen color.
      ..color = stroke.tool == DrawingTool.eraser
          ? paperColor
          : stroke.color.withValues(
              alpha: stroke.color.a * stroke.tool.opacity,
            );
  }

  /// Draws [stroke] onto [canvas].
  ///
  /// Multi-point strokes are drawn as the stroke's own incrementally-built
  /// [Stroke.path]; a single-point stroke (a tap) is drawn as a filled dot
  /// with diameter equal to the stroke width so taps leave a visible mark.
  static void paint(
    Canvas canvas,
    Stroke stroke, {
    required Color paperColor,
  }) => paintStroke(canvas, stroke, buildPaint(stroke, paperColor: paperColor));

  /// Draws [stroke]'s geometry using an already-built [paint].
  static void paintStroke(Canvas canvas, Stroke stroke, Paint paint) {
    if (stroke.points.isEmpty) return;

    if (stroke.points.length == 1) {
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(
        stroke.points.first.offset,
        stroke.effectiveWidth / 2,
        paint,
      );
    } else {
      canvas.drawPath(stroke.path, paint);
    }
  }
}
