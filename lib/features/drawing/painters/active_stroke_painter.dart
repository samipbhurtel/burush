// lib/features/drawing/painters/active_stroke_painter.dart
import 'package:flutter/rendering.dart';

import '../models/stroke.dart';
import 'stroke_painter.dart';

/// Layer 2 painter — renders only the in-progress touch stroke.
///
/// Lives inside its own [RepaintBoundary] above the finished layer. Its
/// [revision] advances on every captured pointer sample, so this layer
/// repaints at pointer-event frequency while the finished layer stays
/// cached. When the gesture ends the controller moves the stroke to the
/// finished layer and this painter's [activeStroke] becomes null, leaving
/// only the committed pixels behind.
class ActiveStrokePainter extends CustomPainter {
  ActiveStrokePainter({
    required this.activeStroke,
    required this.revision,
    required this.paperColor,
  });

  /// The stroke currently being drawn, or null when idle.
  final Stroke? activeStroke;

  /// Value of [DrawingState.activeRevision] at the time the painter was
  /// configured. Repaints on every sample advance.
  final int revision;

  /// The canvas paper surface, used to paint eraser strokes (see
  /// [StrokePainter.buildPaint]).
  final Color paperColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = activeStroke;
    if (stroke == null) return;
    StrokePainter.paint(canvas, stroke, paperColor: paperColor);
  }

  @override
  bool shouldRepaint(covariant ActiveStrokePainter oldDelegate) =>
      oldDelegate.revision != revision;
}
