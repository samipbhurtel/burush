// lib/features/drawing/controllers/drawing_state.dart
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'package:burush/core/constants/app_constants.dart';
import 'package:burush/features/drawing/models/drawing_tool.dart';
import 'package:burush/features/drawing/models/stroke.dart';

/// Immutable snapshot of the entire drawing session.
///
/// The three stroke collections are deliberately kept apart:
///
/// * [finishedStrokes] — committed strokes, read by the finished layer and
///   never rebuilt while a gesture is in progress.
/// * [activeStroke] — the single stroke currently being drawn, isolated so
///   the active layer can repaint at pointer-event frequency without
///   touching the finished layer's raster cache.
/// * [redoStack] — committed strokes removed by `undo()`, held until they are
///   restored by `redo()` or the history timeline resets.
///
/// [finishedRevision] and [activeRevision] are monotonic counters that let
/// the two painters decide whether they actually need to repaint: the
/// finished painter repaints only on commit/undo/redo/clear, the active
/// painter repaints on every sample. The revision fields are the key to the
/// multi-layered repaint boundary system.
@immutable
class DrawingState {
  const DrawingState({
    required this.finishedStrokes,
    required this.activeStroke,
    required this.redoStack,
    required this.selectedTool,
    required this.selectedColor,
    required this.strokeWidth,
    required this.finishedRevision,
    required this.activeRevision,
  });

  /// Initial state: empty canvas, empty history, pen selected, default ink
  /// and width.
  const DrawingState.initial()
    : this(
        finishedStrokes: const <Stroke>[],
        activeStroke: null,
        redoStack: const <Stroke>[],
        selectedTool: DrawingTool.pen,
        selectedColor: const Color(0xFF1E1E1E),
        strokeWidth: AppConstants.defaultStrokeWidth,
        finishedRevision: 0,
        activeRevision: 0,
      );

  /// All committed strokes, in draw order.
  final List<Stroke> finishedStrokes;

  /// The stroke being drawn right now, or null when idle.
  final Stroke? activeStroke;

  /// Committed strokes removed by undo, waiting to be restored by redo.
  ///
  /// Treated as a LIFO stack: `redo()` pops the most recently undone stroke
  /// back onto [finishedStrokes]. Committing a fresh stroke clears the stack
  /// so undo/redo never branches — there is exactly one linear timeline.
  final List<Stroke> redoStack;

  /// Tool for the next stroke.
  final DrawingTool selectedTool;

  /// Color for the next stroke.
  final Color selectedColor;

  /// Width for the next stroke, in logical pixels.
  final double strokeWidth;

  /// Bumped every time [finishedStrokes] changes.
  final int finishedRevision;

  /// Bumped every time [activeStroke] changes or advances.
  final int activeRevision;

  /// True while a gesture is capturing points.
  bool get isDrawing => activeStroke != null;

  /// True when undo has at least one committed stroke to remove.
  bool get canUndo => finishedStrokes.isNotEmpty;

  /// True when there is an undone stroke that redo can restore.
  bool get canRedo => redoStack.isNotEmpty;

  /// Sentinel used by [copyWith] to distinguish "not provided" from
  /// "explicitly set to null" for nullable fields.
  static const Object _unset = Object();

  /// Returns a copy of this state with only the provided fields changed.
  ///
  /// [activeStroke] and [finishedStrokes] may be set to `null`/`[]` to clear
  /// them — pass an explicit value to overwrite, or omit the argument to
  /// keep the current value.
  DrawingState copyWith({
    List<Stroke>? finishedStrokes,
    Object? activeStroke = _unset,
    List<Stroke>? redoStack,
    DrawingTool? selectedTool,
    Color? selectedColor,
    double? strokeWidth,
    int? finishedRevision,
    int? activeRevision,
  }) {
    return DrawingState(
      finishedStrokes: finishedStrokes ?? this.finishedStrokes,
      activeStroke: identical(activeStroke, _unset)
          ? this.activeStroke
          : activeStroke as Stroke?,
      redoStack: redoStack ?? this.redoStack,
      selectedTool: selectedTool ?? this.selectedTool,
      selectedColor: selectedColor ?? this.selectedColor,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      finishedRevision: finishedRevision ?? this.finishedRevision,
      activeRevision: activeRevision ?? this.activeRevision,
    );
  }
}
