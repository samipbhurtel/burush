// lib/features/drawing/controllers/drawing_controller.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;

import 'package:burush/core/constants/app_constants.dart';
import 'package:burush/features/drawing/data/services/export_service.dart';
import 'package:burush/features/drawing/models/drawing_point.dart';
import 'package:burush/features/drawing/models/drawing_tool.dart';
import 'package:burush/features/drawing/models/stroke.dart';

import 'drawing_state.dart';

/// The export pipeline's in-flight action, so the toolbar can show exactly
/// one spinner on exactly the button that is busy: saving to the gallery vs
/// sharing through the OS share sheet are separate actions with separate
/// loading states.
enum ExportAction { none, saving, sharing }

/// The single source of truth for all drawing input.
///
/// Consume it in widgets with:
///
/// ```dart
/// final drawing = ref.watch(drawingControllerProvider);
/// final controller = ref.read(drawingControllerProvider.notifier);
/// ```
///
/// The controller mutates exactly one thing at a time. While a gesture is in
/// progress only [DrawingState.activeStroke] (and its active revision) is
/// touched; [DrawingState.finishedStrokes] is untouched until the gesture
/// ends, so the finished rendering layer never repaints mid-stroke.
final drawingControllerProvider =
    NotifierProvider<DrawingController, DrawingState>(DrawingController.new);

/// Provides the PNG export / share service used by [exportCurrentSketch].
final exportServiceProvider = Provider<ExportService>(
  (ref) => const ExportService(),
);

/// Which export action is currently in flight: [ExportAction.saving] while
/// a drawing is being written to the gallery, [ExportAction.sharing] while
/// a share sheet is being prepared, or [ExportAction.none] when idle.
///
/// Drives the per-button spinners in the toolbar, so saving and sharing
/// never claim the same loading state. Always returns to
/// [ExportAction.none] (even on failure) via the `finally` in
/// [exportCurrentSketch].
final exportStateProvider = StateProvider<ExportAction>(
  (ref) => ExportAction.none,
);

/// Whether the floating toolbar's tool panel is expanded.
///
/// Owned here rather than by the toolbar widget so any part of the app can
/// observe or flip it: [DrawingScreen] keeps an expanded panel on screen and
/// collapses it the moment the user starts drawing. Starts collapsed; flipped
/// by the toolbar handle and cleared by any canvas pointer-down.
final toolbarExpandedProvider = StateProvider<bool>((ref) => false);

/// Exports the current drawing as a PNG to exactly one destination.
///
/// Reads the latest committed strokes and revision from
/// [drawingControllerProvider], drives [exportStateProvider] to the matching
/// per-action loading state ([ExportAction.saving] / [ExportAction.sharing])
/// around the platform call so the UI can show progress, and hands
/// [canvasSize] + [backgroundColor] through to the service so the exported
/// image matches the on-screen canvas exactly.
///
/// With [saveToGalleryOnly] the image is saved to the device photo gallery;
/// otherwise the PNG is shared through the OS share sheet. The two actions
/// are mutually exclusive — a share never writes to the gallery and a
/// gallery save never opens a share sheet.
///
/// When [saveToGalleryOnly] is true and [context] is provided, a
/// confirmation SnackBar ("Saved to Gallery!") is shown after the save
/// completes successfully.
Future<void> exportCurrentSketch(
  WidgetRef ref,
  Size canvasSize,
  Color backgroundColor, {
  bool saveToGalleryOnly = false,
  BuildContext? context,
}) async {
  final state = ref.read(drawingControllerProvider);

  ref.read(exportStateProvider.notifier).state = saveToGalleryOnly
      ? ExportAction.saving
      : ExportAction.sharing;
  try {
    await ref
        .read(exportServiceProvider)
        .exportAndShare(
          strokes: state.finishedStrokes,
          revision: state.finishedRevision,
          canvasSize: canvasSize,
          backgroundColor: backgroundColor,
          saveToGalleryOnly: saveToGalleryOnly,
        );
    if (saveToGalleryOnly && context != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved to Gallery!')));
    }
  } finally {
    ref.read(exportStateProvider.notifier).state = ExportAction.none;
  }
}

/// Handles stroke lifecycle (start, update, end, cancel), history management
/// (undo, redo, clear) and the selection settings captured by each stroke.
///
/// ## State management model
///
/// The controller is a Riverpod [Notifier] over an immutable [DrawingState]
/// snapshot. Every mutation assigns a brand-new [DrawingState] via [copyWith]
/// and releases it through `state =`, which notifies the widgets watching
/// [drawingControllerProvider]. Because the state is immutable, a mutation
/// can only ever swap the whole snapshot — there is no partial update to
/// synchronize and no way for a stale reader to observe a half-applied
/// change.
///
/// During a gesture the controller touches exactly one field at a time:
///
/// * [startStroke] / [updateStroke] mutate only [DrawingState.activeStroke]
///   (plus [DrawingState.activeRevision]) — the finished layer's data stays
///   byte-identical, so the cached raster underneath is never repainted
///   while the pointer is down.
/// * [endStroke] is the sole moment where [DrawingState.finishedStrokes]
///   grows: the active stroke is frozen and moved to the finished layer, the
///   redo stack is flushed, and [DrawingState.finishedRevision] is bumped so
///   the finished layer repaints exactly once for the whole gesture.
///
/// The two monotonic revision counters are the contract between this
/// controller and the painters: every stroke-affecting change advances one
/// of them, and each painter repaints only when *its* revision moves.
///
/// ## Undo / redo stack logic
///
/// Undo/redo follow a single linear timeline, never a tree:
///
/// * `undo()` pops the newest committed stroke off
///   [DrawingState.finishedStrokes] and pushes it onto
///   [DrawingState.redoStack] (LIFO), so `redo()` can restore strokes in
///   their original draw order.
/// * Committing a fresh stroke wipes [DrawingState.redoStack] — a new action
///   invalidates every undone action, which keeps history linear instead of
///   branching after an undo.
/// * `clearCanvas()` wipes both the strokes and the redo stack, because
///   undo has nothing to build on once the canvas has been cleared.
///
/// Each history operation advances [DrawingState.finishedRevision] once, so
/// the finished layer repaints exactly once per undo/redo/clear.
class DrawingController extends Notifier<DrawingState> {
  /// Monotonic counter producing stable, session-unique stroke IDs.
  int _nextStrokeId = 0;

  @override
  DrawingState build() => const DrawingState.initial();

  /// Begins a new stroke at [position] using the current tool/color/width.
  ///
  /// The stroke is created active with a growable points list and its first
  /// sample is recorded immediately, so even a pure tap produces a dot.
  void startStroke(Offset position, {double pressure = 1.0}) {
    final stroke = Stroke.begin(
      id: 'stroke_${_nextStrokeId++}',
      tool: state.selectedTool,
      color: state.selectedColor,
      width: state.strokeWidth,
    );
    stroke.append(DrawingPoint.fromOffset(position, pressure: pressure));

    state = state.copyWith(
      activeStroke: stroke,
      activeRevision: state.activeRevision + 1,
    );
  }

  /// Appends [position] to the active stroke, if any.
  ///
  /// Samples closer than [AppConstants.minStrokePointDistance] to the
  /// previous one are discarded to remove touch-sensor jitter — except for
  /// the very first continuation point, so slow, precise gestures still
  /// produce a line rather than degenerating into a dot.
  void updateStroke(Offset position, {double pressure = 1.0}) {
    final active = state.activeStroke;
    if (active == null) return;

    final points = active.points;
    final last = points.last.offset;
    final distanceSquared = (position - last).distanceSquared;

    if (points.length > 1 &&
        distanceSquared < AppConstants.minStrokePointDistanceSquared) {
      return;
    }

    active.append(DrawingPoint.fromOffset(position, pressure: pressure));
    state = state.copyWith(activeRevision: state.activeRevision + 1);
  }

  /// Commits the active stroke and moves it from the active layer to the
  /// finished layer.
  ///
  /// The pointer-up [position] is appended first (unless it lands within the
  /// jitter threshold) so the stroke's tip ends exactly beneath the stylus
  /// when the gesture lifts. [activeStroke] is then cleared — the key
  /// moment where the two layers swap ownership of the stroke.
  ///
  /// Committing also empties [DrawingState.redoStack]: a brand-new stroke
  /// invalidates every undone stroke, keeping history a single linear
  /// timeline (undo-redo-undo-redo) instead of a branching tree.
  void endStroke({Offset? position, double pressure = 1.0}) {
    final active = state.activeStroke;
    if (active == null) return;

    if (position != null && active.points.isNotEmpty) {
      final last = active.points.last.offset;
      if ((position - last).distanceSquared >=
          AppConstants.minStrokePointDistanceSquared) {
        active.append(DrawingPoint.fromOffset(position, pressure: pressure));
      }
    }

    state = state.copyWith(
      finishedStrokes: [...state.finishedStrokes, active.freeze()],
      activeStroke: null,
      redoStack: const <Stroke>[],
      finishedRevision: state.finishedRevision + 1,
      activeRevision: state.activeRevision + 1,
    );
  }

  /// Discards the in-progress stroke without committing it.
  ///
  /// Used on pointer cancel (e.g. the OS reclaims the gesture). The finished
  /// layer is untouched; only the active layer repaints to clear the line.
  void cancelStroke() {
    if (state.activeStroke == null) return;
    state = state.copyWith(
      activeStroke: null,
      activeRevision: state.activeRevision + 1,
    );
  }

  /// Selects the tool for upcoming strokes.
  void setTool(DrawingTool tool) => state = state.copyWith(selectedTool: tool);

  /// Selects the color for upcoming strokes.
  void setColor(Color color) => state = state.copyWith(selectedColor: color);

  /// Selects the width (logical pixels) for upcoming strokes.
  void setStrokeWidth(double width) =>
      state = state.copyWith(strokeWidth: width);

  /// Reverts the most recent committed stroke.
  ///
  /// The last entry of [DrawingState.finishedStrokes] is moved onto
  /// [DrawingState.redoStack] and the finished revision is bumped so the
  /// background layer repaints once. When there is nothing to undo this is a
  /// no-op. The active in-progress stroke, if any, is left untouched.
  void undo() {
    if (!state.canUndo) return;

    final finished = state.finishedStrokes;
    state = state.copyWith(
      finishedStrokes: finished.sublist(0, finished.length - 1),
      redoStack: [...state.redoStack, finished.last],
      finishedRevision: state.finishedRevision + 1,
    );
  }

  /// Re-applies the most recently undone stroke.
  ///
  /// The top of [DrawingState.redoStack] is moved back onto
  /// [DrawingState.finishedStrokes] in its original draw order and the
  /// finished revision is bumped. When the redo stack is empty this is a
  /// no-op.
  void redo() {
    if (!state.canRedo) return;

    final redo = state.redoStack;
    state = state.copyWith(
      finishedStrokes: [...state.finishedStrokes, redo.last],
      redoStack: redo.sublist(0, redo.length - 1),
      finishedRevision: state.finishedRevision + 1,
    );
  }

  /// Wipes every committed stroke and the whole redo history.
  ///
  /// Because undo no longer has anything to build on after a clear, the
  /// [DrawingState.redoStack] is flushed alongside [DrawingState.finishedStrokes]
  /// and the finished revision is bumped once so the layer repaints. Any
  /// in-progress stroke is left untouched.
  void clearCanvas() => state = state.copyWith(
    finishedStrokes: const <Stroke>[],
    redoStack: const <Stroke>[],
    finishedRevision: state.finishedRevision + 1,
  );
}
