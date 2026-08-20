// test/floating_toolbar_test.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burush/core/constants/app_colors.dart';
import 'package:burush/core/constants/app_constants.dart';
import 'package:burush/features/drawing/controllers/drawing_controller.dart';
import 'package:burush/features/drawing/data/services/export_service.dart';
import 'package:burush/features/drawing/models/drawing_tool.dart';
import 'package:burush/features/drawing/models/stroke.dart';
import 'package:burush/features/drawing/presentation/drawing_screen.dart';
import 'package:burush/features/drawing/presentation/widgets/floating_toolbar.dart';
import 'package:burush/main.dart';

/// An [ExportService] that records the export request and blocks until
/// [gate] completes, so tests can observe the in-flight spinner state.
class _FakeExportService extends ExportService {
  _FakeExportService({required this.gate, required this.onExport});

  final Completer<void> gate;
  final void Function(
    List<Stroke> strokes,
    Size canvasSize,
    Color backgroundColor,
  )
  onExport;

  /// The [saveToGalleryOnly] flag of the most recent export request, so
  /// tests can verify which action (gallery or share) was triggered.
  bool? lastSaveToGalleryOnly;

  @override
  Future<void> exportAndShare({
    required List<Stroke> strokes,
    required int revision,
    required Size canvasSize,
    required Color backgroundColor,
    required bool saveToGalleryOnly,
  }) async {
    lastSaveToGalleryOnly = saveToGalleryOnly;
    onExport(strokes, canvasSize, backgroundColor);
    await gate.future;
  }
}

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: BurushApp()));
  }

  /// Taps the main action icon to reveal the collapsible tool panel.
  Future<void> expandToolbar(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('toolbar-toggle')));
    await tester.pumpAndSettle();
  }

  /// The dimming applied to the history button behind [key].
  double historyOpacity(WidgetTester tester, String key) => tester
      .widget<AnimatedOpacity>(
        find
            .descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      )
      .opacity;

  /// Whether the history button behind [key] is interactive.
  bool historyEnabled(WidgetTester tester, String key) =>
      tester
          .widget<GestureDetector>(
            find
                .descendant(
                  of: find.byKey(Key(key)),
                  matching: find.byType(GestureDetector),
                )
                .first,
          )
          .onTap !=
      null;

  ProviderContainer containerFor(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(FloatingToolbar)));

  testWidgets('toolbar starts collapsed and reveals the panel on toggle', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    // Collapsed: only the main action icon is visible.
    expect(find.byKey(const Key('toolbar-toggle')), findsOneWidget);
    expect(find.byKey(const Key('undo-button')), findsNothing);
    expect(find.byIcon(Icons.draw), findsNothing);

    // Expanded: every control is present.
    await expandToolbar(tester);

    expect(find.byIcon(Icons.draw), findsOneWidget); // pen
    expect(find.byIcon(Icons.brush), findsOneWidget); // brush
    expect(find.byIcon(Icons.highlight), findsOneWidget); // highlighter
    expect(find.byIcon(Icons.auto_fix_normal), findsOneWidget); // eraser
    expect(find.byKey(const Key('width-2')), findsOneWidget);
    expect(find.byKey(const Key('width-6')), findsOneWidget);
    expect(find.byKey(const Key('width-12')), findsOneWidget);
    expect(find.byKey(const Key('color-button')), findsOneWidget);
    expect(find.byKey(const Key('undo-button')), findsOneWidget);
    expect(find.byKey(const Key('redo-button')), findsOneWidget);
    expect(find.byKey(const Key('clear-button')), findsOneWidget);

    // Toggling again collapses the panel.
    await tester.tap(find.byKey(const Key('toolbar-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('undo-button')), findsNothing);
    expect(find.byIcon(Icons.edit), findsNothing);
  });

  testWidgets('starting to draw auto-collapses an expanded toolbar', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);
    expect(find.byKey(const Key('undo-button')), findsOneWidget);
    expect(containerFor(tester).read(toolbarExpandedProvider), isTrue);

    // A canvas touch collapses the panel before the stroke starts.
    final gesture = await tester.startGesture(const Offset(200, 300));
    await tester.pump();
    expect(containerFor(tester).read(toolbarExpandedProvider), isFalse);

    // The panel subtree is dropped once its shrink animation completes.
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('undo-button')), findsNothing);

    // The stroke itself still began.
    expect(
      containerFor(tester).read(drawingControllerProvider).activeStroke,
      isNotNull,
    );

    await gesture.up();
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      hasLength(1),
    );
  });

  testWidgets('auto-collapse never moves the toolbar to the touch position', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    // Park the toolbar at a specific free-floating spot (middle of screen).
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-140, -160),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();
    final parked = tester.getTopLeft(find.byKey(const Key('toolbar-toggle')));

    await expandToolbar(tester);
    expect(
      tester.getTopLeft(find.byKey(const Key('toolbar-toggle'))),
      isNot(equals(parked)),
      reason: 'the expanded panel is nudged for on-screen fit',
    );

    // Touch a completely different, empty area of the canvas (middle-left)
    // and draw a short line there — far from the toolbar.
    final gesture = await tester.startGesture(const Offset(120, 300));
    await gesture.moveBy(const Offset(40, 20));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    // The toolbar collapsed in place and returned to its parked position;
    // it must NOT be at (or near) the pen's touch coordinates.
    expect(containerFor(tester).read(toolbarExpandedProvider), isFalse);
    final after = tester.getTopLeft(find.byKey(const Key('toolbar-toggle')));
    expect(after.dx, closeTo(parked.dx, 1));
    expect(after.dy, closeTo(parked.dy, 1));
    expect((after - const Offset(120, 300)).distance, greaterThan(200));
  });

  testWidgets('tapping a tool icon switches the active tool', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byIcon(Icons.brush));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).selectedTool,
      DrawingTool.brush,
    );

    await tester.tap(find.byIcon(Icons.highlight));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).selectedTool,
      DrawingTool.highlighter,
    );

    await tester.tap(find.byIcon(Icons.auto_fix_normal));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).selectedTool,
      DrawingTool.eraser,
    );
  });

  testWidgets('toolbar taps do not start a stroke on the canvas', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byIcon(Icons.draw));
    await tester.pump();

    expect(
      containerFor(tester).read(drawingControllerProvider).activeStroke,
      isNull,
    );
    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      isEmpty,
    );
  });

  testWidgets('width buttons update the stroke width', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byKey(const Key('width-12')));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).strokeWidth,
      AppConstants.strokeWidthThick,
    );

    await tester.tap(find.byKey(const Key('width-2')));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).strokeWidth,
      AppConstants.strokeWidthThin,
    );
  });

  /// The preview dot color rendered by the width option with the given size.
  Color widthDotColor(WidgetTester tester, int width) {
    final container = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(Key('width-$width')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    return (container.decoration! as BoxDecoration).color!;
  }

  testWidgets('the default width is a preset, so exactly one dot is '
      'highlighted with the current ink at startup', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    // The engine's initial width must coincide with one of the discrete
    // preset sizes (the medium one), otherwise no dot would be selected.
    expect(
      containerFor(tester).read(drawingControllerProvider).strokeWidth,
      AppConstants.strokeWidthMedium,
    );

    final faded = Colors.grey.withValues(alpha: 0.4);
    final ink = containerFor(
      tester,
    ).read(drawingControllerProvider).selectedColor;

    // The matching dot is tinted with the live ink…
    expect(widthDotColor(tester, 6), ink);
    // …and the non-matching ones render as faded grey placeholders.
    expect(widthDotColor(tester, 2), faded);
    expect(widthDotColor(tester, 12), faded);
  });

  testWidgets('width dots follow the ink: the selected dot tints and the '
      'deselected ones stay grey', (WidgetTester tester) async {
    await pumpApp(tester);
    await expandToolbar(tester);
    final faded = Colors.grey.withValues(alpha: 0.4);

    // Pick the thin width: its dot takes the ink, medium fades out.
    await tester.tap(find.byKey(const Key('width-2')));
    await tester.pump();
    final ink = containerFor(
      tester,
    ).read(drawingControllerProvider).selectedColor;
    expect(widthDotColor(tester, 2), ink);
    expect(widthDotColor(tester, 6), faded);

    // Changing the ink re-tints the selected dot (still thin).
    await tester.tap(find.byKey(const Key('color-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('swatch-${AppColors.softRed.toARGB32()}')),
    );
    await tester.pumpAndSettle();
    expect(widthDotColor(tester, 2), AppColors.softRed);
    expect(widthDotColor(tester, 6), faded);
  });

  testWidgets('color button opens the palette dialog and picks a color', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byKey(const Key('color-button')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);

    // Choose soft red from the dialog.
    await tester.tap(
      find.byKey(ValueKey('swatch-${AppColors.softRed.toARGB32()}')),
    );
    await tester.pumpAndSettle();

    expect(
      containerFor(tester).read(drawingControllerProvider).selectedColor,
      AppColors.softRed,
    );
  });

  testWidgets('color button shows a contrast-aware palette icon', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    expect(find.byIcon(Icons.palette), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('color-button')),
        matching: find.byIcon(Icons.palette),
      ),
      findsOneWidget,
    );
  });

  testWidgets('palette dialog renders the built-in custom HSV picker', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byKey(const Key('color-button')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byKey(const Key('sv-picker')), findsOneWidget);
    expect(find.byKey(const Key('hue-slider')), findsOneWidget);
    expect(find.byKey(const Key('custom-color-preview')), findsOneWidget);
    expect(find.byKey(const Key('use-custom-color')), findsOneWidget);
  });

  testWidgets('tapping the SV field previews a custom color, Done commits it', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byKey(const Key('color-button')));
    await tester.pumpAndSettle();

    // Tap the top-right corner of the SV box = full saturation + value.
    final rect = tester.getRect(find.byKey(const Key('sv-picker')));
    await tester.tapAt(Offset(rect.right - 1, rect.top + 1));
    await tester.pump();

    final saturation = (rect.width - 1) / rect.width;
    final brightValue = 1 - 1 / rect.height;
    final expected = HSVColor.fromAHSV(1, 0, saturation, brightValue).toColor();

    // The ink is applied live while the dialog stays open.
    expect(
      containerFor(tester).read(drawingControllerProvider).selectedColor,
      expected,
    );
    expect(find.byType(AlertDialog), findsOneWidget);

    // Done applies the same color again and closes the dialog.
    await tester.tap(find.byKey(const Key('use-custom-color')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(
      containerFor(tester).read(drawingControllerProvider).selectedColor,
      expected,
    );
  });

  testWidgets('dragging the hue slider previews a new hue', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.tap(find.byKey(const Key('color-button')));
    await tester.pumpAndSettle();

    // Give the custom color full saturation first, otherwise the hue
    // component is unobservable (achromatic colors read back hue 0).
    final rect = tester.getRect(find.byKey(const Key('sv-picker')));
    await tester.tapAt(Offset(rect.right - 1, rect.top + 1));
    await tester.pump();
    expect(
      HSVColor.fromColor(
        containerFor(tester).read(drawingControllerProvider).selectedColor,
      ).hue,
      0,
    );

    // A moderate drag (the sheet's compact track spans ~250dp, so a long
    // drag would overshoot into the 360° red that reads back as hue 0).
    await tester.drag(find.byKey(const Key('hue-slider')), const Offset(40, 0));
    await tester.pump();

    final after = containerFor(
      tester,
    ).read(drawingControllerProvider).selectedColor;
    expect(HSVColor.fromColor(after).hue, greaterThan(0));
  });

  testWidgets('undo and redo are disabled and inert on an empty canvas', (
    WidgetTester tester,
  ) async {
    // Phone-like tall viewport: the expanded panel (~664dp with the eraser
    // and stacked color/clear) must stay fully on screen for the history
    // buttons to be reachable.
    tester.view.physicalSize = const Size(2400, 2700); // 800x900 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await pumpApp(tester);
    await expandToolbar(tester);

    expect(historyOpacity(tester, 'undo-button'), 0.35);
    expect(historyOpacity(tester, 'redo-button'), 0.35);
    expect(historyEnabled(tester, 'undo-button'), isFalse);
    expect(historyEnabled(tester, 'redo-button'), isFalse);

    await tester.tap(find.byKey(const Key('undo-button')));
    await tester.pump();

    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      isEmpty,
    );
    expect(
      containerFor(tester).read(drawingControllerProvider).redoStack,
      isEmpty,
    );
  });

  testWidgets('undo and redo toggle with the history state', (
    WidgetTester tester,
  ) async {
    // Phone-like tall viewport so the anchored-expanded panel (which now
    // includes the eraser and stacked color/clear groups) keeps its history
    // row reachable.
    tester.view.physicalSize = const Size(2400, 2700); // 800x900 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await pumpApp(tester);
    await expandToolbar(tester);

    // Two committed strokes make undo available. Each canvas touch
    // auto-collapses the panel, so re-expand before reaching the history.
    await tester.drag(find.byType(DrawingScreen), const Offset(120, 60));
    await tester.pump();
    await tester.drag(find.byType(DrawingScreen), const Offset(-120, -60));
    await tester.pump();
    await expandToolbar(tester);

    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      hasLength(2),
    );
    expect(historyEnabled(tester, 'undo-button'), isTrue);
    expect(historyEnabled(tester, 'redo-button'), isFalse);

    await tester.tap(find.byKey(const Key('undo-button')));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      hasLength(1),
    );
    expect(
      containerFor(tester).read(drawingControllerProvider).canRedo,
      isTrue,
    );
    expect(historyEnabled(tester, 'redo-button'), isTrue);

    await tester.tap(find.byKey(const Key('redo-button')));
    await tester.pump();
    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      hasLength(2),
    );
    expect(
      containerFor(tester).read(drawingControllerProvider).canRedo,
      isFalse,
    );
    expect(historyEnabled(tester, 'undo-button'), isTrue);
  });

  testWidgets('toolbar can be dragged anywhere without drawing', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    final before = tester.getTopLeft(find.byKey(const Key('toolbar-toggle')));

    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-140, -160),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();

    // The toolbar followed the pointer exactly.
    final after = tester.getTopLeft(find.byKey(const Key('toolbar-toggle')));
    expect(after.dx, closeTo(before.dx - 140, 1));
    expect(after.dy, closeTo(before.dy - 160, 1));

    // Dragging the toolbar never draws on the canvas.
    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      isEmpty,
    );
    expect(
      containerFor(tester).read(drawingControllerProvider).activeStroke,
      isNull,
    );

    // A wild drag cannot push the toolbar off-screen.
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(2000, 2000),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();

    final bounds = tester.getRect(find.byKey(const Key('toolbar-toggle')));
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.top, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(screen.width));
    expect(bounds.bottom, lessThanOrEqualTo(screen.height));
  });

  testWidgets('toolbar expands upward with the handle at the bottom in the '
      'lower half', (WidgetTester tester) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    // Anchored bottom-right = lower half → the panel grows up from the handle.
    final toggleTop = tester
        .getTopLeft(find.byKey(const Key('toolbar-toggle')))
        .dy;
    final undoTop = tester.getTopLeft(find.byKey(const Key('undo-button'))).dy;
    expect(toggleTop, greaterThan(undoTop));
  });

  testWidgets('toolbar expands downward with the handle at the top in the '
      'upper half', (WidgetTester tester) async {
    await pumpApp(tester);

    // Drag the toolbar into the upper half of the screen.
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-140, -400),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();
    expect(
      tester.getTopLeft(find.byKey(const Key('toolbar-toggle'))).dy,
      lessThan(300),
    );

    await expandToolbar(tester);

    // Upper half → the handle sits on top and the panel expands downward.
    final toggleTop = tester
        .getTopLeft(find.byKey(const Key('toolbar-toggle')))
        .dy;
    final undoTop = tester.getTopLeft(find.byKey(const Key('undo-button'))).dy;
    expect(toggleTop, lessThan(undoTop));
  });

  testWidgets('expanding near the top keeps the panel on screen and returns '
      'to the drag position on collapse', (WidgetTester tester) async {
    await pumpApp(tester);

    // Park the toolbar low in the upper half, where a downward-expanding
    // panel would run off the bottom of a 600 px viewport.
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-140, -332),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();
    final dragTop = tester
        .getTopLeft(find.byKey(const Key('toolbar-toggle')))
        .dy;
    expect(dragTop, greaterThan(150)); // in the upper half

    await expandToolbar(tester);

    // The panel was nudged up so the whole expanded toolbar is visible.
    expect(
      tester.getTopLeft(find.byKey(const Key('toolbar-toggle'))).dy,
      lessThan(dragTop),
    );
    final undo = tester.getRect(find.byKey(const Key('undo-button')));
    expect(undo.top, greaterThanOrEqualTo(16));
    expect(undo.bottom, lessThanOrEqualTo(600 - 16));

    // Collapsing returns smoothly to the exact dragged position.
    await tester.tap(find.byKey(const Key('toolbar-toggle')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const Key('toolbar-toggle'))).dy,
      closeTo(dragTop, 1),
    );
  });

  testWidgets('expanding near the bottom keeps the panel fully on screen', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    // Park the toolbar in the lower half, where an upward-expanding panel
    // would run off the top of the viewport.
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-140, -60),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();

    await expandToolbar(tester);

    final undo = tester.getRect(find.byKey(const Key('undo-button')));
    expect(undo.top, greaterThanOrEqualTo(16));
    expect(undo.bottom, lessThanOrEqualTo(600 - 16));

    // The handle stays at the bottom, panel above it.
    final toggleTop = tester
        .getTopLeft(find.byKey(const Key('toolbar-toggle')))
        .dy;
    expect(toggleTop, greaterThan(undo.bottom));
  });

  testWidgets('expanding in the middle of a tall screen does not move the '
      'toolbar', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(2400, 3600); // 800x1200 @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await pumpApp(tester);

    // Drag the toolbar to a comfortable middle position of the tall screen.
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-140, -732),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();
    final dragTop = tester
        .getTopLeft(find.byKey(const Key('toolbar-toggle')))
        .dy;

    await expandToolbar(tester);

    // Enough room on both sides → the toolbar stays exactly where it was.
    expect(
      tester.getTopLeft(find.byKey(const Key('toolbar-toggle'))).dy,
      closeTo(dragTop, 1),
    );

    // And everything still fits the taller viewport.
    final undo = tester.getRect(find.byKey(const Key('undo-button')));
    expect(undo.top, greaterThanOrEqualTo(16));
    expect(undo.bottom, lessThanOrEqualTo(1200 - 16));
  });

  testWidgets('clear canvas wipes the drawing only after confirmation', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await expandToolbar(tester);

    await tester.drag(find.byType(DrawingScreen), const Offset(120, 60));
    await tester.pump();

    // The canvas touch collapsed the panel; reopen it for the clear flow.
    await expandToolbar(tester);

    // Cancelling the confirmation keeps the drawing intact.
    await tester.tap(find.byKey(const Key('clear-button')));
    await tester.pumpAndSettle();
    expect(find.text('Clear Canvas?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cancel-clear')));
    await tester.pumpAndSettle();
    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      hasLength(1),
    );

    // Confirming wipes the canvas and the history.
    await tester.tap(find.byKey(const Key('clear-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-clear')));
    await tester.pumpAndSettle();

    expect(
      containerFor(tester).read(drawingControllerProvider).finishedStrokes,
      isEmpty,
    );
    expect(
      containerFor(tester).read(drawingControllerProvider).canUndo,
      isFalse,
    );
    expect(historyEnabled(tester, 'undo-button'), isFalse);
  });

  testWidgets('share button exports the drawing and shows progress', (
    WidgetTester tester,
  ) async {
    final gate = Completer<void>();
    final calls =
        <({List<Stroke> strokes, Size canvasSize, Color backgroundColor})>[];
    final fake = _FakeExportService(
      gate: gate,
      onExport: (strokes, canvasSize, backgroundColor) {
        calls.add((
          strokes: strokes,
          canvasSize: canvasSize,
          backgroundColor: backgroundColor,
        ));
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [exportServiceProvider.overrideWithValue(fake)],
        child: const BurushApp(),
      ),
    );
    await expandToolbar(tester);

    // Draw one stroke so there is something to export. The canvas touch
    // auto-collapses the panel; reopen it before tapping share.
    await tester.drag(find.byType(DrawingScreen), const Offset(120, 60));
    await tester.pump();
    await expandToolbar(tester);
    final strokes = containerFor(
      tester,
    ).read(drawingControllerProvider).finishedStrokes;
    expect(strokes, hasLength(1));

    await tester.tap(find.byKey(const Key('share-button')));
    await tester.pump();

    // While the export is in flight the button shows a progress spinner and
    // only the sharing state is active (the save button stays idle).
    expect(
      find.descendant(
        of: find.byKey(const Key('share-button')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('save-button')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(
      containerFor(tester).read(exportStateProvider),
      ExportAction.sharing,
    );

    // Completing the export clears the spinner and resets the state.
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(containerFor(tester).read(exportStateProvider), ExportAction.none);
    expect(calls, hasLength(1));
    expect(calls.single.strokes, same(strokes));
    expect(calls.single.canvasSize, const Size(800, 600));
    expect(calls.single.backgroundColor, isA<Color>());
    // The share action is share-only: no gallery write is requested.
    expect(fake.lastSaveToGalleryOnly, isFalse);
    expect(find.text('Saved to Gallery!'), findsNothing);
  });

  testWidgets('save-to-gallery runs a gallery-only export and confirms '
      'with a SnackBar', (WidgetTester tester) async {
    final gate = Completer<void>();
    final fake = _FakeExportService(
      gate: gate,
      onExport: (strokes, canvasSize, backgroundColor) {},
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [exportServiceProvider.overrideWithValue(fake)],
        child: const BurushApp(),
      ),
    );
    await expandToolbar(tester);

    await tester.tap(find.byKey(const Key('save-button')));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const Key('save-button')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    // Only the save button is busy; the share button keeps its icon.
    expect(
      find.descendant(
        of: find.byKey(const Key('share-button')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(containerFor(tester).read(exportStateProvider), ExportAction.saving);
    expect(find.text('Saved to Gallery!'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(fake.lastSaveToGalleryOnly, isTrue);
    expect(find.text('Saved to Gallery!'), findsOneWidget);
    expect(containerFor(tester).read(exportStateProvider), ExportAction.none);
  });

  testWidgets('toolbar is nudged back into view and the drawing survives a '
      'screen resize', (WidgetTester tester) async {
    await pumpApp(tester);

    // Draw a committed stroke so state preservation across the relayout is
    // observable.
    await tester.drag(find.byType(DrawingScreen), const Offset(120, 60));
    await tester.pump();

    // Park the toolbar near the bottom-right corner of the 800x600 viewport.
    await tester.drag(
      find.byKey(const Key('toolbar-toggle')),
      const Offset(-40, -80),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pump();
    final before = tester.getTopLeft(find.byKey(const Key('toolbar-toggle')));

    // "Rotate" to a 500x400 viewport — the dragged position now exceeds the
    // new width and height, so the toolbar must be re-clamped inside.
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    final after = tester.getTopLeft(find.byKey(const Key('toolbar-toggle')));
    expect(after.dx, lessThan(before.dx)); // nudged left into view
    expect(after.dy, lessThan(before.dy)); // nudged up into view

    final bounds = tester.getRect(find.byKey(const Key('toolbar-toggle')));
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.top, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(500));
    expect(bounds.bottom, lessThanOrEqualTo(400));

    // The drawing state and committed strokes survived the relayout.
    final state = containerFor(tester).read(drawingControllerProvider);
    expect(state.finishedStrokes, hasLength(1));
    expect(state.canUndo, isTrue);
  });

  testWidgets('preset chip grid adapts its column count to the screen width', (
    WidgetTester tester,
  ) async {
    Future<int> presetColumns() async {
      await tester.tap(find.byKey(const Key('color-button')));
      await tester.pumpAndSettle();
      final grid = tester.widget<GridView>(find.byType(GridView));
      return (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount;
    }

    await pumpApp(tester);
    await expandToolbar(tester);

    // 800dp wide viewport → the full 8-column grid.
    expect(await presetColumns(), 8);

    // Dismiss, then shrink to a 320dp phone-portrait viewport → 4 columns.
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(640, 1280); // 320x640 @2x
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    expect(await presetColumns(), 4);
  });
}
