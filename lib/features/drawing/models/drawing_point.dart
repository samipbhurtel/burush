// lib/features/drawing/models/drawing_point.dart
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// A single captured sample along a stroke.
///
/// Unlike a raw [Offset], a [DrawingPoint] also carries [pressure] metadata
/// captured from the input device (0.0 = hovering, 1.0 = normal touch, and
/// higher values for hard stylus presses). Pressure is stored for future
/// pressure-sensitive width modulation; the Phase 2 smoothing pipeline only
/// consumes the [Offset] coordinates.
@immutable
class DrawingPoint {
  const DrawingPoint._({
    required this.x,
    required this.y,
    required this.pressure,
  });

  /// Creates a point from a screen-space [Offset] with optional pressure.
  ///
  /// [pressure] is clamped to the 0.0–1.0 range so devices that report
  /// out-of-range values never corrupt the stroke data.
  factory DrawingPoint.fromOffset(Offset offset, {double pressure = 1.0}) {
    return DrawingPoint._(
      x: offset.dx,
      y: offset.dy,
      pressure: pressure.clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Horizontal position in logical pixels.
  final double x;

  /// Vertical position in logical pixels.
  final double y;

  /// Normalized input pressure (0.0–1.0).
  final double pressure;

  /// The point as a screen-space [Offset] for the geometry pipeline.
  Offset get offset => Offset(x, y);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DrawingPoint &&
        other.x == x &&
        other.y == y &&
        other.pressure == pressure;
  }

  @override
  int get hashCode => Object.hash(x, y, pressure);

  @override
  String toString() => 'DrawingPoint($x, $y, p=$pressure)';
}
