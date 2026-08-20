// test/stroke_painter_test.dart
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burush/features/drawing/models/drawing_point.dart';
import 'package:burush/features/drawing/models/drawing_tool.dart';
import 'package:burush/features/drawing/models/stroke.dart';
import 'package:burush/features/drawing/painters/stroke_painter.dart';

void main() {
  const ink = Color(0xFF123456);
  const paper = Color(0xFFFFFFFF);

  Stroke strokeWith(DrawingTool tool) =>
      Stroke.begin(id: 's', tool: tool, color: ink, width: 4.0)
        ..append(DrawingPoint.fromOffset(const Offset(10, 10)));

  group('tool-specific paint', () {
    test('pen: opaque ink, round cap, standard width, srcOver', () {
      final paint = StrokePainter.buildPaint(
        strokeWith(DrawingTool.pen),
        paperColor: paper,
      );

      expect(paint.strokeCap, StrokeCap.round);
      expect(paint.strokeWidth, closeTo(4.0, 1e-9));
      expect(paint.color.a, closeTo(1.0, 1e-9));
      expect(paint.blendMode, BlendMode.srcOver);
    });

    test('brush: 70% opacity, round cap, 1.5x width, srcOver', () {
      final paint = StrokePainter.buildPaint(
        strokeWith(DrawingTool.brush),
        paperColor: paper,
      );

      expect(paint.strokeCap, StrokeCap.round);
      expect(paint.strokeWidth, closeTo(6.0, 1e-9));
      expect(paint.color.a, closeTo(0.7, 1e-6));
      expect(paint.blendMode, BlendMode.srcOver);
    });

    test('highlighter: 40% opacity, square cap, 3x width, multiply', () {
      final paint = StrokePainter.buildPaint(
        strokeWith(DrawingTool.highlighter),
        paperColor: paper,
      );

      expect(paint.strokeCap, StrokeCap.square);
      expect(paint.strokeWidth, closeTo(12.0, 1e-9));
      expect(paint.color.a, closeTo(0.4, 1e-6));
      expect(paint.blendMode, BlendMode.multiply);
    });

    test('eraser: paints the paper color, round cap, 2.5x width, srcOver', () {
      final paint = StrokePainter.buildPaint(
        strokeWith(DrawingTool.eraser),
        paperColor: paper,
      );

      expect(paint.strokeCap, StrokeCap.round);
      expect(paint.strokeWidth, closeTo(10.0, 1e-9));
      expect(paint.color, paper, reason: 'clears by painting the background');
      expect(paint.blendMode, BlendMode.srcOver);
    });

    test('the effective width scales the selected width per tool', () {
      expect(strokeWith(DrawingTool.pen).effectiveWidth, closeTo(4.0, 1e-9));
      expect(strokeWith(DrawingTool.brush).effectiveWidth, closeTo(6.0, 1e-9));
      expect(
        strokeWith(DrawingTool.highlighter).effectiveWidth,
        closeTo(12.0, 1e-9),
      );
      expect(
        strokeWith(DrawingTool.eraser).effectiveWidth,
        closeTo(10.0, 1e-9),
      );
    });
  });
}
