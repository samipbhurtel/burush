// lib/features/drawing/painters/finished_strokes_painter.dart
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import '../models/stroke.dart';
import 'stroke_painter.dart';

/// Layer 1 painter — renders all committed strokes cached in state.
///
/// Lives inside its own [RepaintBoundary] and only repaints when
/// [revision] changes (i.e. once per committed stroke or canvas clear),
/// never while a gesture is in progress. This is the layer that gives the
/// app its performance: once a stroke is committed, its pixels are cached
/// and never re-rasterized during later gestures.
///
/// The first paint for a given `(strokes, revision)` pair records the whole
/// layer into a [ui.Picture]; every later paint replays that recording with
/// a single [Canvas.drawPicture]. The expensive part — converting every
/// captured sample into smoothed [Path] geometry — therefore runs exactly
/// once per committed layer state instead of once per paint.
///
/// The cache is static because the layer builds a fresh painter instance on
/// every change, so instance fields would be discarded before the next
/// paint. It is keyed by the strokes list identity, [revision] and
/// [paperColor]: together they uniquely identify a committed layer state
/// (state is immutable, the list is replaced on every
/// commit/undo/redo/clear, and the revision is monotonic), so a stale
/// recording can never be replayed.
class FinishedStrokesPainter extends CustomPainter {
  FinishedStrokesPainter({
    required this.strokes,
    required this.revision,
    required this.paperColor,
  });

  /// All committed strokes, in draw order.
  final List<Stroke> strokes;

  /// Value of [DrawingState.finishedRevision] at the time the painter was
  /// configured. The layer repaints only when this value moves forward.
  final int revision;

  /// The canvas paper surface. Eraser strokes repaint with this color
  /// instead of their captured ink (see [StrokePainter.buildPaint]), so it
  /// must match the ColoredBox beneath the layers for clears to be seamless.
  final Color paperColor;

  /// Recording of the most recent committed layer state, plus the key that
  /// produced it. Shared across painter instances (see class docs).
  static ui.Picture? _cachedPicture;
  static List<Stroke>? _cachedStrokes;
  static int _cachedRevision = -1;
  static Color _cachedPaper = const Color(0x00000000);

  @override
  void paint(Canvas canvas, Size size) {
    if (!identical(strokes, _cachedStrokes) ||
        revision != _cachedRevision ||
        paperColor != _cachedPaper) {
      final recorder = ui.PictureRecorder();
      final recordCanvas = Canvas(recorder);
      for (final stroke in strokes) {
        StrokePainter.paint(recordCanvas, stroke, paperColor: paperColor);
      }
      _cachedPicture?.dispose();
      _cachedPicture = recorder.endRecording();
      _cachedStrokes = strokes;
      _cachedRevision = revision;
      _cachedPaper = paperColor;
    }
    canvas.drawPicture(_cachedPicture!);
  }

  @override
  bool shouldRepaint(covariant FinishedStrokesPainter oldDelegate) =>
      oldDelegate.revision != revision || oldDelegate.paperColor != paperColor;
}
