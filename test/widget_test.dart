// test/widget_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burush/features/drawing/controllers/drawing_controller.dart';
import 'package:burush/features/drawing/painters/active_stroke_painter.dart';
import 'package:burush/features/drawing/painters/finished_strokes_painter.dart';
import 'package:burush/features/drawing/presentation/drawing_screen.dart';
import 'package:burush/main.dart';

void main() {
  testWidgets('App boots straight into the drawing canvas', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: BurushApp()));

    expect(find.byType(DrawingScreen), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('Canvas exposes the two layered repaint boundaries', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: BurushApp()));

    // The two canvas layers use our painters, each isolated in its own
    // RepaintBoundary. Toolbar and framework internals add extra
    // CustomPaint/RepaintBoundary widgets, so match by painter type.
    bool isCanvasPaint(Widget widget) =>
        widget is CustomPaint &&
        (widget.painter is FinishedStrokesPainter ||
            widget.painter is ActiveStrokePainter);

    bool isCanvasBoundary(Widget widget) =>
        widget is RepaintBoundary &&
        widget.child is CustomPaint &&
        isCanvasPaint(widget.child as CustomPaint);

    expect(find.byWidgetPredicate(isCanvasPaint), findsNWidgets(2));
    expect(find.byWidgetPredicate(isCanvasBoundary), findsNWidgets(2));
  });

  testWidgets('Dragging commits a stroke to the controller state', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: BurushApp()));

    await tester.drag(find.byType(DrawingScreen), const Offset(120, 60));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DrawingScreen)),
    );
    final state = container.read(drawingControllerProvider);

    expect(state.finishedStrokes, hasLength(1));
    expect(state.finishedStrokes.single.isComplete, isTrue);
    expect(state.activeStroke, isNull);
  });

  testWidgets(
    'Finished layer does not rebuild while a gesture is in progress',
    (WidgetTester tester) async {
      await tester.pumpWidget(const ProviderScope(child: BurushApp()));

      FinishedStrokesPainter finishedPainter() =>
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint &&
                          widget.painter is FinishedStrokesPainter,
                    ),
                  )
                  .painter
              as FinishedStrokesPainter;

      final before = finishedPainter();

      final gesture = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(12, 6));
        await tester.pump();
        // Pointer moves only bump the active revision; the strict equality of
        // select() must leave the finished layer's painter untouched.
        expect(
          finishedPainter(),
          same(before),
          reason: 'finished layer rebuilt mid-gesture at move $i',
        );
      }
      await gesture.up();
      await tester.pump();

      // Committing the stroke bumps finishedRevision, so the layer now swaps
      // in a fresh painter instance.
      expect(finishedPainter(), isNot(same(before)));
    },
  );
}
