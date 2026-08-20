// test/drawing_controller_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burush/features/drawing/controllers/drawing_controller.dart';
import 'package:burush/features/drawing/controllers/drawing_state.dart';
import 'package:burush/features/drawing/models/drawing_tool.dart';

void main() {
  late ProviderContainer container;
  late DrawingController controller;

  setUp(() {
    container = ProviderContainer();
    controller = container.read(drawingControllerProvider.notifier);
  });

  tearDown(() {
    container.dispose();
  });

  DrawingState readState() => container.read(drawingControllerProvider);

  group('initial state', () {
    test('starts with an empty canvas and pen selected', () {
      final state = readState();
      expect(state.finishedStrokes, isEmpty);
      expect(state.activeStroke, isNull);
      expect(state.isDrawing, isFalse);
      expect(state.selectedTool, DrawingTool.pen);
      expect(state.finishedRevision, 0);
      expect(state.activeRevision, 0);
    });
  });

  group('stroke lifecycle', () {
    test('start, update and end commits exactly one finished stroke', () {
      controller.startStroke(const Offset(10, 10));

      var state = readState();
      expect(state.isDrawing, isTrue);
      expect(state.activeStroke, isNotNull);
      expect(state.activeStroke!.pointCount, 1);
      expect(state.finishedStrokes, isEmpty);

      controller.updateStroke(const Offset(30, 20));
      controller.updateStroke(const Offset(50, 30));
      expect(readState().activeStroke!.pointCount, 3);

      controller.endStroke(position: const Offset(70, 40));

      state = readState();
      expect(state.isDrawing, isFalse);
      expect(state.activeStroke, isNull);
      expect(state.finishedStrokes, hasLength(1));

      final committed = state.finishedStrokes.single;
      expect(committed.isComplete, isTrue);
      expect(committed.pointCount, 4);
      expect(committed.start, const Offset(10, 10));
      expect(committed.end, const Offset(70, 40));
    });

    test(
      'active stroke stays isolated from finished strokes while drawing',
      () {
        controller.startStroke(const Offset(0, 0));
        controller.updateStroke(const Offset(10, 10));

        final finishedBefore = readState().finishedStrokes;
        final finishedRevisionBefore = readState().finishedRevision;

        // More moves must not leak into the finished layer.
        controller.updateStroke(const Offset(20, 20));
        controller.updateStroke(const Offset(30, 30));

        final state = readState();
        expect(state.finishedStrokes, same(finishedBefore));
        expect(state.finishedRevision, finishedRevisionBefore);
        expect(state.activeStroke!.pointCount, 4);
      },
    );

    test('jitter samples below the min distance are discarded', () {
      controller.startStroke(const Offset(10, 10));
      // First continuation point is always accepted (accurate start of line).
      controller.updateStroke(const Offset(10.5, 10.5));
      // (11,11) is ~0.7px from the last point — below threshold, dropped.
      controller.updateStroke(const Offset(11, 11));
      controller.updateStroke(const Offset(50, 50));

      // Kept: 10,10 -> 10.5,10.5 -> 50,50.
      expect(readState().activeStroke!.pointCount, 3);
    });

    test('endStroke seals the stroke tip with the pointer-up position', () {
      controller.startStroke(const Offset(10, 10));
      controller.updateStroke(const Offset(30, 30));
      controller.endStroke(position: const Offset(45, 45));

      final committed = readState().finishedStrokes.single;
      expect(committed.pointCount, 3);
      expect(committed.end, const Offset(45, 45));
    });

    test('cancelStroke discards the active stroke without committing', () {
      controller.startStroke(const Offset(10, 10));
      controller.updateStroke(const Offset(20, 20));
      controller.cancelStroke();

      final state = readState();
      expect(state.isDrawing, isFalse);
      expect(state.activeStroke, isNull);
      expect(state.finishedStrokes, isEmpty);
    });
  });

  group('settings', () {
    test('tool, color and width are captured by the next stroke', () {
      const color = Color(0xFF112233);
      controller.setTool(DrawingTool.highlighter);
      controller.setColor(color);
      controller.setStrokeWidth(7.5);

      controller.startStroke(const Offset(5, 5));

      final active = readState().activeStroke!;
      expect(active.tool, DrawingTool.highlighter);
      expect(active.color, color);
      expect(active.width, 7.5);
    });

    test('clearCanvas wipes committed strokes only', () {
      controller.startStroke(const Offset(1, 1));
      controller.endStroke();

      controller.startStroke(const Offset(2, 2));
      controller.clearCanvas();

      final state = readState();
      expect(state.finishedStrokes, isEmpty);
      expect(state.activeStroke, isNotNull);
    });
  });

  group('history management', () {
    test('undo moves the last committed stroke onto the redo stack', () {
      controller.startStroke(const Offset(10, 10));
      controller.endStroke(position: const Offset(20, 20));
      controller.startStroke(const Offset(30, 30));
      controller.endStroke(position: const Offset(40, 40));

      var state = readState();
      expect(state.finishedStrokes, hasLength(2));
      expect(state.canUndo, isTrue);
      expect(state.canRedo, isFalse);

      final lastId = state.finishedStrokes.last.id;

      controller.undo();

      state = readState();
      expect(state.finishedStrokes, hasLength(1));
      expect(state.canUndo, isTrue);
      expect(state.canRedo, isTrue);
      expect(state.redoStack.single.id, lastId);
    });

    test('redo restores undone strokes in their original draw order', () {
      controller.startStroke(const Offset(10, 10));
      controller.endStroke(position: const Offset(20, 20));
      controller.startStroke(const Offset(30, 30));
      controller.endStroke(position: const Offset(40, 40));

      final idsBefore = readState().finishedStrokes.map((s) => s.id).toList();

      controller.undo();
      controller.undo();
      expect(readState().finishedStrokes, isEmpty);
      expect(readState().canUndo, isFalse);
      expect(readState().canRedo, isTrue);

      controller.redo();
      expect(readState().finishedStrokes.single.id, idsBefore[0]);

      controller.redo();
      expect(readState().finishedStrokes.map((s) => s.id).toList(), idsBefore);
      expect(readState().canRedo, isFalse);
    });

    test('undo and redo are no-ops on empty stacks', () {
      final revisionBefore = readState().finishedRevision;

      controller.undo();
      controller.redo();

      final state = readState();
      expect(state.finishedStrokes, isEmpty);
      expect(state.redoStack, isEmpty);
      expect(state.finishedRevision, revisionBefore);
    });

    test('committing a new stroke resets the redo timeline', () {
      controller.startStroke(const Offset(10, 10));
      controller.endStroke(position: const Offset(20, 20));
      controller.undo();
      expect(readState().canRedo, isTrue);

      controller.startStroke(const Offset(50, 50));
      controller.endStroke(position: const Offset(60, 60));

      final state = readState();
      expect(state.redoStack, isEmpty);
      expect(state.canRedo, isFalse);
      expect(state.finishedStrokes, hasLength(1));
    });

    test('undo and redo bump the finished revision once each', () {
      controller.startStroke(const Offset(10, 10));
      controller.endStroke(position: const Offset(20, 20));

      final revisionAfterCommit = readState().finishedRevision;

      controller.undo();
      expect(readState().finishedRevision, revisionAfterCommit + 1);

      controller.redo();
      expect(readState().finishedRevision, revisionAfterCommit + 2);
    });

    test('clearCanvas wipes both finished strokes and the redo stack', () {
      controller.startStroke(const Offset(10, 10));
      controller.endStroke(position: const Offset(20, 20));
      controller.startStroke(const Offset(30, 30));
      controller.endStroke(position: const Offset(40, 40));
      controller.undo();

      expect(readState().canUndo, isTrue);
      expect(readState().canRedo, isTrue);

      controller.clearCanvas();

      final state = readState();
      expect(state.finishedStrokes, isEmpty);
      expect(state.redoStack, isEmpty);
      expect(state.canUndo, isFalse);
      expect(state.canRedo, isFalse);
    });
  });
}
