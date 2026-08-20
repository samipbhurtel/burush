// test/stroke_path_test.dart
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:burush/features/drawing/models/drawing_point.dart';
import 'package:burush/features/drawing/models/drawing_tool.dart';
import 'package:burush/features/drawing/models/stroke.dart';

/// Reference implementation of the midpoint quadratic Bézier scheme that
/// `Stroke.append`/`freeze` replaces. Rebuilds the path from raw samples in
/// one pass; used to prove the incrementally-grown model path is identical.
Path buildReferencePath(List<Offset> points) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  if (points.length == 2) {
    path.lineTo(points[1].dx, points[1].dy);
    return path;
  }
  for (var i = 1; i < points.length - 1; i++) {
    final anchor = (points[i] + points[i + 1]) / 2;
    path.quadraticBezierTo(points[i].dx, points[i].dy, anchor.dx, anchor.dy);
  }
  path.lineTo(points.last.dx, points.last.dy);
  return path;
}

/// Samples [samples] equally-spaced positions along every contour of [path].
List<Offset> samplePath(Path path, int samples) {
  final result = <Offset>[];
  for (final metric in path.computeMetrics()) {
    for (var i = 0; i < samples; i++) {
      final tangent = metric.getTangentForOffset(
        metric.length * i / (samples - 1),
      );
      result.add(tangent?.position ?? Offset.zero);
    }
  }
  return result;
}

/// Commits a stroke built incrementally from [points] via [Stroke.append].
Stroke commitStroke(List<Offset> points) {
  final stroke = Stroke.begin(
    id: 'test-stroke',
    tool: DrawingTool.pen,
    color: const Color(0xFF000000),
    width: 4,
  );
  for (final point in points) {
    stroke.append(DrawingPoint.fromOffset(point));
  }
  return stroke.freeze();
}

void main() {
  group('incremental path', () {
    for (final pointCount in [3, 4, 5, 8, 16]) {
      test('matches the reference builder for $pointCount points', () {
        final points = List.generate(
          pointCount,
          (i) => Offset(3.0 + i * 11.0, 40.0 + i * i * 1.7 - (i % 3) * 9.0),
        );

        final model = commitStroke(points).path;
        final reference = buildReferencePath(points);

        expect(
          model.computeMetrics().single.length,
          moreOrLessEquals(reference.computeMetrics().single.length),
          reason: 'total path length must match',
        );
        final modelSamples = samplePath(model, 64);
        final referenceSamples = samplePath(reference, 64);
        expect(modelSamples, hasLength(referenceSamples.length));
        for (var i = 0; i < modelSamples.length; i++) {
          expect(
            (modelSamples[i] - referenceSamples[i]).distance,
            lessThan(1e-6),
            reason: 'sample $i of the incremental path diverged',
          );
        }
      });
    }

    test('two samples seal as a straight line on freeze', () {
      final stroke = commitStroke([const Offset(0, 0), const Offset(10, 0)]);

      final samples = samplePath(stroke.path, 3);
      expect(samples, hasLength(3));
      expect(samples.first, const Offset(0, 0));
      expect(samples[1], const Offset(5, 0));
      expect(samples.last, const Offset(10, 0));
    });

    test('a single sample leaves only a moveTo (dot marker)', () {
      final stroke = commitStroke([const Offset(4, 7)]);

      expect(stroke.path.computeMetrics(), isEmpty);
      expect(stroke.pointCount, 1);
    });

    test('an empty stroke has no geometry at all', () {
      final stroke = Stroke.begin(
        id: 'empty',
        tool: DrawingTool.pen,
        color: const Color(0xFF000000),
        width: 2,
      );

      expect(stroke.path.computeMetrics(), isEmpty);
      expect(stroke.freeze().path.computeMetrics(), isEmpty);
    });

    test('freeze seals the deferred tail onto the last sample', () {
      final stroke = Stroke.begin(
        id: 'tail',
        tool: DrawingTool.pen,
        color: const Color(0xFF000000),
        width: 2,
      );
      stroke.append(DrawingPoint.fromOffset(const Offset(0, 0)));
      stroke.append(DrawingPoint.fromOffset(const Offset(10, 0)));
      stroke.append(DrawingPoint.fromOffset(const Offset(20, 0)));

      // While active, the path ends on the midpoint of the last two samples.
      expect(
        samplePath(stroke.path, 2).last,
        const Offset(15, 0),
        reason: 'the tail segment must be deferred while active',
      );

      // Freeze seals the straight segment onto the final sample.
      final committed = stroke.freeze();
      expect(samplePath(committed.path, 2).last, const Offset(20, 0));
      expect(
        committed.path.computeMetrics().single.length,
        moreOrLessEquals(
          buildReferencePath([
            const Offset(0, 0),
            const Offset(10, 0),
            const Offset(20, 0),
          ]).computeMetrics().single.length,
        ),
      );
    });
  });
}
