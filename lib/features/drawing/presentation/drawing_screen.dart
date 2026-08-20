// lib/features/drawing/presentation/drawing_screen.dart
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../controllers/drawing_controller.dart';
import '../painters/active_stroke_painter.dart';
import '../painters/finished_strokes_painter.dart';
import 'widgets/floating_toolbar.dart';

/// The fullscreen drawing canvas.
///
/// Runs in immersive sticky mode so 100% of the screen is canvas. Raw
/// pointer input is captured by a [Listener] and forwarded to the
/// [DrawingController], which owns all drawing state — this widget contains
/// no local stroke state at all.
///
/// ## Multi-layered repaint boundaries
///
/// The canvas is a [Stack] with three layers, from bottom to top:
///
/// 1. **Paper** — the theme surface color.
/// 2. **Finished layer** — every committed stroke. Because each layer
///    subscribes to only its own part of the state, it rebuilds (and thus
///    repaints) only once per committed stroke.
/// 3. **Active layer** — the in-progress stroke at pointer-event frequency
///    while the finished layer's cached raster stays untouched.
///
/// The [Listener] deliberately wraps **only** the canvas layers: the toolbar
/// sits above it as a [Positioned] sibling, so taps on the toolbar never
/// start strokes on the canvas beneath it. The toolbar is additionally
/// isolated in its own [RepaintBoundary] so its animations and rebuilds can
/// never trigger a canvas repaint.
///
/// ## Draggable toolbar
///
/// The toolbar is wrapped in a [GestureDetector] (plus the [Positioned]), so
/// it floats freely: the user can drag it anywhere on the canvas. The drag
/// converts the anchored bottom-right placement into a free [Offset] the
/// moment the pointer moves, and clamps it so the toolbar always stays fully
/// inside the viewport. Dragging it never draws — the [Listener] is a sibling
/// of the toolbar, not an ancestor.
///
/// The panel's expanded state is owned by [toolbarExpandedProvider] (not by
/// this screen): this screen only *observes* it for edge-safe positioning and
/// collapses it when a canvas pointer-down starts a stroke, so the tool panel
/// can never cover the drawing the user is about to make.
class DrawingScreen extends ConsumerStatefulWidget {
  const DrawingScreen({super.key});

  @override
  ConsumerState<DrawingScreen> createState() => _DrawingScreenState();
}

class _DrawingScreenState extends ConsumerState<DrawingScreen> {
  /// The toolbar's free-floating top-left position once the user has dragged
  /// it; null while it is still anchored to the bottom-right corner.
  ///
  /// This is the *collapsed* (user) position: while the tool panel is
  /// expanded the toolbar may be nudged away from the screen edges so the
  /// expanded panel stays fully visible, and it always animates back here.
  Offset? _toolbarPosition;

  /// The toolbar's measured size at the last drag update, used to clamp the
  /// drag inside the viewport and to decide the expansion direction.
  Size? _toolbarSize;

  /// The toolbar's height in its collapsed state, measured while dragging.
  double _collapsedToolbarHeight = 0;

  /// The glass panel's natural height, reported by [FloatingToolbar] once
  /// measured. `collapsed height + panel height` = the expanded height used
  /// by [_clampExpandedTop].
  double _panelHeight = 0;

  /// Whether the user is currently dragging the toolbar. While dragging the
  /// toolbar follows the finger instantly; otherwise position changes are
  /// animated (220 ms, easeOutCubic) via the [AnimatedPositioned].
  bool _dragging = false;

  /// Distance kept between the toolbar and the screen edges (also respects
  /// system insets via [MediaQuery.paddingOf]).
  static const double _toolbarScreenMargin = AppConstants.spacingMd;

  /// The viewport size from the last [didChangeDependencies]. When it changes
  /// (rotation, iPad split view) the dragged toolbar is re-clamped into the
  /// new bounds, so it can never end up stranded off-screen.
  Size? _lastViewportSize;

  /// Measures the toolbar so dragging can clamp it inside the viewport.
  final GlobalKey _toolbarDragKey = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final viewport = MediaQuery.of(context).size;
    if (viewport == _lastViewportSize) return;
    _lastViewportSize = viewport;

    // Nothing to re-clamp while the toolbar is still anchored (right/bottom
    // placement adapts to any viewport by itself) or was never dragged.
    final position = _toolbarPosition;
    final size = _toolbarSize;
    if (position == null || size == null) return;

    // Clamp each axis independently so the whole toolbar stays visible after
    // a rotation or split-view change. Guard against a viewport narrower /
    // shorter than the toolbar itself (aggressive split view), where the
    // clamped range would be empty.
    final maxX = viewport.width - size.width;
    final maxY = viewport.height - size.height;
    setState(() {
      _toolbarPosition = Offset(
        maxX >= 0 ? position.dx.clamp(0.0, maxX) : 0,
        maxY >= 0 ? position.dy.clamp(0.0, maxY) : 0,
      );
    });
  }

  /// Whether the tool panel should expand **upward** (handle at the bottom).
  ///
  /// True while the toolbar sits in the lower half of the screen (including
  /// the default bottom-right anchoring); false in the upper half, where the
  /// handle moves to the top and the panel expands downward.
  bool get _expandUpward {
    if (_toolbarPosition == null) return true;
    final viewport = MediaQuery.of(context).size;
    final toolbarCenterDy =
        _toolbarPosition!.dy + (_toolbarSize?.height ?? 0) / 2;
    return toolbarCenterDy > viewport.height / 2;
  }

  /// The vertical position the toolbar should render at.
  ///
  /// Collapsed (or while anchored): the user's drag position, verbatim.
  /// Expanded: that position clamped so the whole panel stays on screen.
  ///
  /// Reads [toolbarExpandedProvider] via `ref.read` because [build] already
  /// watches it — the getter is only reached during a rebuild, so the value
  /// is always current.
  double get _displayedToolbarTop {
    final dragTop = _toolbarPosition?.dy;
    if (dragTop == null || !ref.read(toolbarExpandedProvider)) {
      return dragTop ?? 0;
    }
    return _clampExpandedTop(dragTop);
  }

  /// Clamps [dragTop] so the expanded toolbar (toggle + panel) fits fully
  /// inside the viewport with a 16 dp margin on every side, respecting the
  /// system insets.
  ///
  /// The clamp range *is* the "middle area": any drag position already
  /// inside `[minTop, maxTop]` is returned unchanged, so the toolbar only
  /// moves when the expanded panel would actually overflow the screen.
  ///
  /// When the expanded toolbar is taller than the viewport (small phones or
  /// landscape), the range is empty and `double.clamp` would throw; the
  /// toolbar then pins to the top margin so the panel stays as visible as
  /// possible instead of crashing.
  double _clampExpandedTop(double dragTop) {
    final viewport = MediaQuery.of(context).size;
    final padding = MediaQuery.paddingOf(context);
    final expandedHeight = _collapsedToolbarHeight + _panelHeight;
    final minTop = padding.top + _toolbarScreenMargin;
    final maxTop =
        viewport.height -
        padding.bottom -
        _toolbarScreenMargin -
        expandedHeight;
    if (maxTop < minTop) return minTop;
    return dragTop.clamp(minTop, maxTop);
  }

  /// Caches the measured panel height so [_clampExpandedTop] can compute the
  /// expanded height. Rebuilding this screen is cheap: the canvas layers are
  /// const children of the [Stack], so they are not rebuilt or repainted.
  void _handlePanelHeightMeasured(double height) {
    if (height == _panelHeight) return;
    setState(() => _panelHeight = height);
  }

  /// Moves the toolbar with the pointer, clamped so it always stays fully
  /// inside the viewport.
  ///
  /// On the first update the toolbar is still anchored via `right`/`bottom`;
  /// its current top-left (global ≈ stack-local on this full-screen canvas)
  /// is materialized as the starting [Offset], after which the [Positioned]
  /// switches to `left`/`top` and the toolbar follows the finger freely.
  void _toolbarDragUpdate(DragUpdateDetails details) {
    final box =
        _toolbarDragKey.currentContext?.findRenderObject() as RenderBox?;
    final toolbarSize = box?.size ?? Size.zero;
    _toolbarSize = toolbarSize;
    if (!ref.read(toolbarExpandedProvider)) {
      _collapsedToolbarHeight = toolbarSize.height;
    }
    final viewport = MediaQuery.of(context).size;
    final anchored = box?.localToGlobal(Offset.zero) ?? Offset.zero;

    setState(() {
      final position = (_toolbarPosition ?? anchored) + details.delta;
      _toolbarPosition = Offset(
        position.dx.clamp(0.0, viewport.width - toolbarSize.width),
        position.dy.clamp(0.0, viewport.height - toolbarSize.height),
      );
    });
  }

  void _toolbarDragStart(DragStartDetails details) {
    setState(() => _dragging = true);
  }

  void _toolbarDragEnd(DragEndDetails details) {
    setState(() => _dragging = false);
  }

  void _toolbarDragCancel() {
    setState(() => _dragging = false);
  }

  @override
  void initState() {
    super.initState();
    // Hide the OS status bar and navigation bar for a true edge-to-edge canvas.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // Seed the ink color from the theme so new strokes automatically match
    // the current brightness (light paper / dark charcoal). The frame
    // callback is required: Theme.of depends on inherited widgets and
    // writing to a provider is only allowed outside the build phase.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(drawingControllerProvider.notifier)
          .setColor(Theme.of(context).colorScheme.onSurface);
    });
  }

  @override
  void dispose() {
    // Restore system UI when this screen is torn down.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _handlePointerDown(PointerDownEvent event) {
    // Canvas input takes priority over the tool panel: any touch outside the
    // toolbar collapses an expanded panel, so the drawing surface stays clean
    // until the user explicitly re-opens the tools.
    if (ref.read(toolbarExpandedProvider)) {
      ref.read(toolbarExpandedProvider.notifier).state = false;
    }
    ref
        .read(drawingControllerProvider.notifier)
        .startStroke(event.localPosition, pressure: event.pressure);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    ref
        .read(drawingControllerProvider.notifier)
        .updateStroke(event.localPosition, pressure: event.pressure);
  }

  void _handlePointerUp(PointerUpEvent event) {
    ref
        .read(drawingControllerProvider.notifier)
        .endStroke(position: event.localPosition, pressure: event.pressure);
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    ref.read(drawingControllerProvider.notifier).cancelStroke();
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    // Subscribe to the panel's expansion state so this screen rebuilds
    // whenever it flips — including the auto-collapse that fires on a canvas
    // pointer-down — and the AnimatedPositioned eases the toolbar back to
    // the user's drag position. Without this watch, the last built
    // (clamped, expanded) `top` would stick after a canvas-touch collapse,
    // leaving the toolbar stranded away from where the user parked it.
    ref.watch(toolbarExpandedProvider);

    return Scaffold(
      // The paper surface is painted by the stack's bottom layer instead.
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // --- Canvas layers (captured by the Listener) ---
          Listener(
            // Claim the entire viewport for pointer events, even over the
            // transparent painting layers.
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handlePointerDown,
            onPointerMove: _handlePointerMove,
            onPointerUp: _handlePointerUp,
            onPointerCancel: _handlePointerCancel,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Layer 0 — the paper itself.
                ColoredBox(color: surface),
                // Layer 1 — committed strokes, cached raster.
                const _FinishedStrokesLayer(),
                // Layer 2 — the live stroke, repainted per pointer event.
                const _ActiveStrokeLayer(),
              ],
            ),
          ),
          // --- Floating toolbar (sibling of the Listener, so its taps are
          //     never interpreted as canvas input). It additionally claims
          //     its own bounding box with an opaque Listener + opaque
          //     GestureDetector, so a touch on the toolbar is fully consumed
          //     and can never bleed into the drawing engine below. Once the
          //     user drags it, the anchored right/bottom placement gives way
          //     to the free left/top offset from _toolbarDragUpdate.
          //
          // AnimatedPositioned eases the toolbar between the user's dragged
          // position and the edge-safe position while the panel expands /
          // collapses (220 ms easeOutCubic); while dragging, updates are
          // instant so the toolbar never lags the finger.
          //
          // Note: a plain Padding is used instead of SafeArea — SafeArea's
          // `minimum` is applied on every side even with left/top: false,
          // which would silently shift the toolbar by the margin once it
          // switches to left/top anchoring.
          AnimatedPositioned(
            duration: _dragging ? Duration.zero : AppConstants.durationToolbar,
            curve: Curves.easeOutCubic,
            left: _toolbarPosition?.dx,
            top: _toolbarPosition == null ? null : _displayedToolbarTop,
            right: _toolbarPosition == null ? 0 : null,
            bottom: _toolbarPosition == null ? 0 : null,
            child: Padding(
              padding: const EdgeInsets.only(
                right: AppConstants.spacingMd,
                bottom: AppConstants.spacingMd,
              ),
              child: Listener(
                // Absolute isolation from the canvas Listener below: an
                // opaque Listener with an empty handler makes the toolbar's
                // whole bounding box a hard hit-test boundary, so a touch
                // landing anywhere on it is claimed here and never reaches
                // the drawing layer — no auto-collapse, no stray stroke.
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {},
                child: GestureDetector(
                  key: _toolbarDragKey,
                  behavior: HitTestBehavior.opaque,
                  // 'down' (not the default 'start') so the movement that
                  // earns the pan is delivered as the first onPanUpdate —
                  // 'start' swallows it into onPanStart instead, making the
                  // toolbar appear to ignore the first drag.
                  dragStartBehavior: DragStartBehavior.down,
                  onPanStart: _toolbarDragStart,
                  onPanUpdate: _toolbarDragUpdate,
                  onPanEnd: _toolbarDragEnd,
                  onPanCancel: _toolbarDragCancel,
                  child: RepaintBoundary(
                    child: FloatingToolbar(
                      expandUpward: _expandUpward,
                      onPanelHeightMeasured: _handlePanelHeightMeasured,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Layer 1: the committed-strokes repaint boundary.
///
/// Subscribes to only `(finishedStrokes, finishedRevision)` so it rebuilds
/// exclusively when a stroke is committed or the canvas is cleared. That
/// selectivity is strict, not just efficient: the watched record compares
/// element-wise, `List.==` is identity, and `copyWith` passes the same list
/// instance through for unrelated updates — so pointer events, tool changes
/// and the active stroke can never rebuild (or repaint) this layer.
class _FinishedStrokesLayer extends ConsumerWidget {
  const _FinishedStrokesLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (strokes, revision) = ref.watch(
      drawingControllerProvider.select(
        (state) => (state.finishedStrokes, state.finishedRevision),
      ),
    );

    return RepaintBoundary(
      child: CustomPaint(
        isComplex: strokes.isNotEmpty,
        painter: FinishedStrokesPainter(
          strokes: strokes,
          revision: revision,
          // The paper surface beneath the layers: eraser strokes repaint
          // with exactly this color, so clears are seamless.
          paperColor: Theme.of(context).colorScheme.surface,
        ),
        size: Size.infinite,
      ),
    );
  }
}

/// Layer 2: the active-stroke repaint boundary.
///
/// Subscribes to only `(activeStroke, activeRevision)` so every captured
/// sample repaints this layer without disturbing the finished layer.
class _ActiveStrokeLayer extends ConsumerWidget {
  const _ActiveStrokeLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (activeStroke, revision) = ref.watch(
      drawingControllerProvider.select(
        (state) => (state.activeStroke, state.activeRevision),
      ),
    );

    return RepaintBoundary(
      child: CustomPaint(
        isComplex: activeStroke != null,
        painter: ActiveStrokePainter(
          activeStroke: activeStroke,
          revision: revision,
          paperColor: Theme.of(context).colorScheme.surface,
        ),
        size: Size.infinite,
      ),
    );
  }
}
