// lib/features/drawing/presentation/widgets/floating_toolbar.dart
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../controllers/drawing_controller.dart';
import '../../models/drawing_tool.dart';

/// The floating, collapsible drawing toolbar pinned to the canvas' bottom
/// corner.
///
/// By default only a compact circular **toggle button** is visible. Tapping
/// it smoothly expands (and tapping again collapses) a vertical glass panel
/// that reveals every drawing control:
///
/// ```text
///    ┌─────────────────────────┐
///    │    ≡  drag handle pill  │
///    │      ↶        ↷         │
///    │     tools: brush        │
///    │            pen          │
///    │            highlighter  │
///    │            eraser       │
///    │     actions: save       │
///    │              share      │
///    │     widths   ◍ ◉ ◯      │
///    │     color ●             │
///    │     clear 🗑            │
///    └─────────────────────────┘
///       ( ✕ toggle below )
/// ```
///
/// * **History** — undo / redo, faded out (0.35 opacity) and non-interactive
///   while there is nothing to undo or redo.
/// * **Tool selector** — one icon per [DrawingTool], stacked vertically; the
///   active tool sits in a filled teal circle with a white glyph. The eraser
///   paints over the canvas with the paper color (see [StrokePainter]).
/// * **Width selector** — discrete thin / medium / thick buttons showing a
///   live preview dot of each stroke width.
/// * **Color button** — the current ink swatch (with a contrast-aware palette
///   glyph); tapping opens a dialog with the [AppColors.palette] and a custom
///   HSV color picker.
/// * **Clear button** — wipes the canvas, guarded by a confirmation dialog so
///   a stray tap can never destroy a drawing.
///
/// ### Expansion animation
///
/// The panel expands above the toggle through an [AnimatedContainer] whose
/// height tweens between 0 and the panel's natural height (measured on first
/// reveal). The panel keeps its natural layout inside the tight height box —
/// [ClipRect] crops the invisible part while [OverflowBox] releases the
/// unconstrained height — so the reveal grows smoothly upward, and the glass
/// shrinks away on collapse. The panel subtree stays mounted during the
/// shrink and is dropped once the tween finishes.
///
/// ### White surface
///
/// The panel is a plain white rounded container with a soft shadow, so the
/// controls stay readable over any canvas content; the active states (tool
/// circle, width dot) are the only color accents.
///
/// ### Draggable
///
/// [DrawingScreen] wraps this widget in a [GestureDetector] + [Positioned],
/// so the whole toolbar can be dragged anywhere on the canvas. The drag
/// logic (free offset, viewport clamping) lives in the screen; this widget
/// only cares about its own panel state.
///
/// [expandUpward] is derived from the toolbar's vertical position: in the
/// lower half of the screen the panel grows **upward** from a bottom handle;
/// in the upper half the handle sits on top and the panel expands
/// **downward**. The expansion is flipped automatically as the toolbar is
/// dragged across the vertical center of the screen.
///
/// ### Riverpod & performance
///
/// The toolbar subscribes to only
/// `(selectedTool, selectedColor, strokeWidth, canUndo, canRedo)` via
/// `select`, so it never rebuilds while a gesture advances the active stroke —
/// the settings UI and the 60 FPS canvas stay fully decoupled. The two history
/// flags change only on commit/undo/redo/clear, i.e. at gesture boundaries.
///
/// The panel's expansion state is owned by [toolbarExpandedProvider], not by
/// this widget: [DrawingScreen] collapses it on any canvas pointer-down and
/// observes it for edge-safe positioning, and this widget merely reflects it.
class FloatingToolbar extends ConsumerStatefulWidget {
  const FloatingToolbar({
    super.key,
    this.expandUpward = true,
    required this.onPanelHeightMeasured,
  });

  /// Whether the tool panel expands upward (handle at the bottom edge).
  ///
  /// When false the handle sits at the top and the panel expands downward.
  final bool expandUpward;

  /// Reports the panel's natural height once measured, so [DrawingScreen]
  /// can compute the toolbar's expanded height for edge-safe positioning.
  final ValueChanged<double> onPanelHeightMeasured;

  @override
  ConsumerState<FloatingToolbar> createState() => _FloatingToolbarState();
}

class _FloatingToolbarState extends ConsumerState<FloatingToolbar>
    with SingleTickerProviderStateMixin {
  /// Whether the panel subtree is mounted. It stays mounted while the
  /// collapse animation shrinks it away, then is dropped (so the collapsed
  /// tree stays as light as a single toggle button).
  bool _panelMounted = false;

  /// The panel's natural height, measured on first reveal so the
  /// [AnimatedContainer] can tween height 0 ↔ natural.
  double? _panelHeight;

  /// Measures the panel's render box to drive the height tween.
  final GlobalKey _panelKey = GlobalKey();

  /// Drives the collapse exit: the panel shrinks (height tween), then this
  /// controller — longer than the tween — fires [AnimationStatus.completed]
  /// to drop the panel subtree. Animation-driven (rather than a bare timer)
  /// so the exit is deterministic even under tests.
  late final AnimationController _collapseController;

  @override
  void initState() {
    super.initState();
    _collapseController = AnimationController(
      vsync: this,
      duration: AppConstants.durationSlow + AppConstants.durationFast,
    )..addStatusListener(_onCollapseStatus);

    // React to the provider-driven expansion state. The panel's lifecycle
    // must follow whichever code flips it — the toggle here, or
    // [DrawingScreen] collapsing on a canvas touch — so it is driven from
    // the provider rather than from widget updates.
    ref.listenManual(toolbarExpandedProvider, (previous, next) {
      if (previous == next) return;
      if (next) {
        // Reveal: mount the panel and measure its natural height next frame.
        setState(() => _panelMounted = true);
        _measurePanel();
      } else {
        // Collapse: let the shrink animation play out, then drop the subtree.
        _schedulePanelRemoval();
      }
    });
  }

  @override
  void dispose() {
    _collapseController.dispose();
    super.dispose();
  }

  void _onCollapseStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        mounted &&
        !ref.read(toolbarExpandedProvider)) {
      setState(() => _panelMounted = false);
    }
  }

  /// Reads the panel's natural height a frame after it is (re)mounted, so
  /// the [AnimatedContainer] can animate from 0 on the next frame.
  void _measurePanel() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ref.read(toolbarExpandedProvider)) return;
      final box = _panelKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      final height = box.size.height;
      if (height == _panelHeight) return;
      setState(() => _panelHeight = height);
      widget.onPanelHeightMeasured(height);
    });
  }

  /// Starts the collapse exit so the panel subtree is dropped once the
  /// collapse tween has finished.
  void _schedulePanelRemoval() {
    _collapseController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final (selectedTool, selectedColor, strokeWidth, canUndo, canRedo) = ref
        .watch(
          drawingControllerProvider.select(
            (state) => (
              state.selectedTool,
              state.selectedColor,
              state.strokeWidth,
              state.canUndo,
              state.canRedo,
            ),
          ),
        );
    final controller = ref.read(drawingControllerProvider.notifier);
    final isExpanded = ref.watch(toolbarExpandedProvider);

    // The glass panel and the toggle, in the order dictated by the expansion
    // direction: handle at the bottom (panel grows upward) or at the top
    // (panel grows downward).
    final panel = AnimatedContainer(
      duration: AppConstants.durationSlow,
      curve: Curves.easeOutCubic,
      // The fixed panel width keeps this column sized even while
      // collapsed, so the toggle below stays anchored to the same edge.
      width: _ToolPanel._panelWidth,
      height: _panelMounted ? (isExpanded ? (_panelHeight ?? 0) : 0) : 0,
      // Bottom alignment grows the panel upward from the handle; top
      // alignment grows it downward below the handle.
      alignment: widget.expandUpward
          ? Alignment.bottomCenter
          : Alignment.topCenter,
      child: ClipRect(
        child: OverflowBox(
          alignment: widget.expandUpward
              ? Alignment.bottomCenter
              : Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: AnimatedOpacity(
            opacity: isExpanded ? 1 : 0,
            duration: AppConstants.durationToolbar,
            curve: Curves.easeOutCubic,
            child: AnimatedScale(
              scale: isExpanded ? 1 : 0.96,
              duration: AppConstants.durationToolbar,
              curve: Curves.easeOutCubic,
              child: _panelMounted
                  ? _ToolPanel(
                      key: _panelKey,
                      canUndo: canUndo,
                      canRedo: canRedo,
                      selectedTool: selectedTool,
                      selectedColor: selectedColor,
                      strokeWidth: strokeWidth,
                      onUndo: controller.undo,
                      onRedo: controller.redo,
                      onSelectTool: controller.setTool,
                      onSelectWidth: controller.setStrokeWidth,
                      onPickColor: () => _showColorPicker(context),
                      onClear: () => _showClearConfirmation(context),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    const handleGap = SizedBox(height: AppConstants.spacingXs);
    final toggle = _ToolbarToggle(
      expanded: isExpanded,
      onTap: () =>
          ref.read(toolbarExpandedProvider.notifier).update((state) => !state),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: widget.expandUpward
          ? [panel, handleGap, toggle]
          : [toggle, handleGap, panel],
    );
  }

  /// Shows the glass palette sheet and applies the picked color immediately.
  ///
  /// Predefined swatches and the custom picker's **Done** action both go
  /// through [onSelect] (apply + close); dragging the custom picker goes
  /// through [onPreview] so the ink updates live behind the sheet.
  Future<void> _showColorPicker(BuildContext context) async {
    final current = ref.read(drawingControllerProvider).selectedColor;
    final controller = ref.read(drawingControllerProvider.notifier);

    // A transparent AlertDialog frame hosts the glass sheet itself, so the
    // BackdropFilter inside it blurs the dimmed scene behind the dialog.
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(AppConstants.spacingLg),
        contentPadding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
        content: _ColorPickerSheet(
          current: current,
          onSelect: (color) {
            controller.setColor(color);
            Navigator.of(dialogContext).pop();
          },
          onPreview: controller.setColor,
        ),
      ),
    );
  }

  /// Guards [DrawingController.clearCanvas] behind a confirmation dialog.
  ///
  /// The dialog returns a bool; the canvas is wiped only when the user
  /// explicitly confirms. Cancelling (or dismissing via the barrier / back
  /// button) leaves the drawing untouched.
  Future<void> _showClearConfirmation(BuildContext context) async {
    final controller = ref.read(drawingControllerProvider.notifier);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.cornerRadiusLarge),
        ),
        title: const Text('Clear Canvas?'),
        content: const Text('This will wipe your drawing.'),
        actions: [
          TextButton(
            key: const Key('cancel-clear'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-clear'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirmed ?? false) {
      controller.clearCanvas();
    }
  }
}

/// The revealed control panel: a white rounded [Column] of five control
/// groups — history, tools, export actions, thickness and color/clear —
/// topped with a drag-handle pill.
class _ToolPanel extends StatelessWidget {
  const _ToolPanel({
    super.key,
    required this.canUndo,
    required this.canRedo,
    required this.selectedTool,
    required this.selectedColor,
    required this.strokeWidth,
    required this.onUndo,
    required this.onRedo,
    required this.onSelectTool,
    required this.onSelectWidth,
    required this.onPickColor,
    required this.onClear,
  });

  final bool canUndo;
  final bool canRedo;
  final DrawingTool selectedTool;
  final Color selectedColor;
  final double strokeWidth;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final ValueChanged<DrawingTool> onSelectTool;
  final ValueChanged<double> onSelectWidth;
  final VoidCallback onPickColor;
  final VoidCallback onClear;

  /// Fixed panel width: three 48dp width buttons (144dp) plus 2x16dp panel
  /// padding so no control ever overflows.
  static const double _panelWidth = 180;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacingSm + AppConstants.spacingXs, // 12
        vertical: AppConstants.spacingLg - AppConstants.spacingXs, // 20
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowInk,
            blurRadius: AppConstants.spacingLg,
            offset: const Offset(0, AppConstants.spacingSm),
          ),
        ],
      ),
      // Transparent Material so the ink ripples of the inner controls
      // render (clipped to the rounded shape by the Container's radius).
      child: Material(
        color: Colors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _DragHandlePill(),
            const SizedBox(height: AppConstants.spacingLg), // group gap
            // History group: undo / redo, evenly spread across the panel.
            SizedBox(
              width: double.infinity,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _HistoryButton(
                    key: const Key('undo-button'),
                    icon: Icons.undo,
                    label: 'Undo',
                    enabled: canUndo,
                    onTap: onUndo,
                  ),
                  _HistoryButton(
                    key: const Key('redo-button'),
                    icon: Icons.redo,
                    label: 'Redo',
                    enabled: canRedo,
                    onTap: onRedo,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppConstants.spacingLg), // group gap
            // Tools group: brush → pen → highlighter, stacked vertically.
            _ToolSelector(activeTool: selectedTool, onSelect: onSelectTool),
            const SizedBox(height: AppConstants.spacingLg), // group gap
            // Actions group: save-to-gallery above, share below.
            const _ExportActions(),
            const SizedBox(height: AppConstants.spacingLg), // group gap
            // Thickness group: three preview dots, evenly spread.
            SizedBox(
              width: double.infinity,
              child: _WidthSelector(
                activeWidth: strokeWidth,
                accent: selectedColor,
                onSelect: onSelectWidth,
              ),
            ),
            const SizedBox(height: AppConstants.spacingLg), // group gap
            // Bottom tools group: color palette above, clear below — stacked
            // vertically like the drawing tools.
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ColorButton(inkColor: selectedColor, onTap: onPickColor),
                const SizedBox(height: AppConstants.spacingMd),
                _ClearButton(onTap: onClear),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The floating circular toggle that reveals / hides the tool panel.
///
/// Collapsed it is a white glass chip with the branded brush glyph; expanded
/// it fills with the brand primary color and morphs into a close icon. The
/// icon swap and the surface color are animated so the toggle reads as the
/// same physical button in both states.
class _ToolbarToggle extends StatelessWidget {
  const _ToolbarToggle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: expanded ? 'Hide drawing tools' : 'Show drawing tools',
      button: true,
      toggled: expanded,
      child: _ScalePress(
        onTap: onTap,
        child: AnimatedContainer(
          key: const Key('toolbar-toggle'),
          duration: AppConstants.durationToolbar,
          curve: Curves.easeOutCubic,
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: expanded ? AppColors.brandPrimary : AppColors.glassWhite,
            boxShadow: [
              BoxShadow(
                color: AppColors.shadowInk,
                blurRadius: AppConstants.spacingSm + AppConstants.spacingXs,
                offset: const Offset(0, AppConstants.spacingXs),
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: AppConstants.durationFast,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              expanded ? Icons.close : Icons.brush_rounded,
              key: ValueKey<bool>(expanded),
              size: AppConstants.spacingLg,
              color: expanded ? Colors.white : AppColors.brandPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The tool icons, one per [DrawingTool], stacked vertically in the
/// presentation order brush → pen → highlighter → eraser.
class _ToolSelector extends StatelessWidget {
  const _ToolSelector({required this.activeTool, required this.onSelect});

  final DrawingTool activeTool;
  final ValueChanged<DrawingTool> onSelect;

  /// The toolbar's display order (differs from the enum declaration order).
  static const List<DrawingTool> _order = [
    DrawingTool.brush,
    DrawingTool.pen,
    DrawingTool.highlighter,
    DrawingTool.eraser,
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final tool in _order)
          _ToolIconButton(
            tool: tool,
            isActive: tool == activeTool,
            onTap: () => onSelect(tool),
          ),
      ],
    );
  }
}

/// The export actions, stacked vertically: save-to-gallery on top, share
/// below.
///
/// Two deliberately separate buttons — one saves the drawing to the device
/// photo gallery, the other opens the OS share sheet. Each rasterizes the
/// drawing through [ExportService] with the matching [saveToGalleryOnly]
/// flag, so a single tap never both saves and shares.
///
/// Each button watches [exportStateProvider] and shows its progress spinner
/// only while *its own* action is in flight ([ExportAction.saving] /
/// [ExportAction.sharing]); both stay inert while any export is running so
/// two exports can never overlap.
class _ExportActions extends StatelessWidget {
  const _ExportActions();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SaveToGalleryButton(),
        SizedBox(height: AppConstants.spacingXs),
        _ShareButton(),
      ],
    );
  }
}

/// Saves the drawing to the device photo gallery and confirms with a
/// SnackBar. Never opens a share sheet.
class _SaveToGalleryButton extends ConsumerWidget {
  const _SaveToGalleryButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = ref.watch(exportStateProvider);
    final saving = action == ExportAction.saving;
    final busy = action != ExportAction.none;

    return Semantics(
      label: 'Save to gallery',
      button: true,
      enabled: !busy,
      child: _ScalePress(
        onTap: busy
            ? null
            : () {
                exportCurrentSketch(
                  ref,
                  MediaQuery.sizeOf(context),
                  Theme.of(context).colorScheme.surface,
                  saveToGalleryOnly: true,
                  context: context,
                );
              },
        child: SizedBox(
          key: const Key('save-button'),
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: AppConstants.durationToolbar,
              curve: Curves.easeOutCubic,
              width: AppConstants.spacingLg + AppConstants.spacingMd,
              height: AppConstants.spacingLg + AppConstants.spacingMd,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: saving
                    ? AppColors.brandPrimary.withValues(alpha: 0.12)
                    : Colors.transparent,
              ),
              child: saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.brandPrimary,
                      ),
                    )
                  : Icon(
                      Icons.download_rounded,
                      size: AppConstants.spacingLg,
                      color: AppColors.iconGray,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shares the drawing through the OS share sheet. Never writes to the
/// gallery.
class _ShareButton extends ConsumerWidget {
  const _ShareButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = ref.watch(exportStateProvider);
    final sharing = action == ExportAction.sharing;
    final busy = action != ExportAction.none;

    return Semantics(
      label: 'Share drawing',
      button: true,
      enabled: !busy,
      child: _ScalePress(
        onTap: busy
            ? null
            : () {
                exportCurrentSketch(
                  ref,
                  MediaQuery.sizeOf(context),
                  Theme.of(context).colorScheme.surface,
                );
              },
        child: SizedBox(
          key: const Key('share-button'),
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: AppConstants.durationToolbar,
              curve: Curves.easeOutCubic,
              width: AppConstants.spacingLg + AppConstants.spacingMd,
              height: AppConstants.spacingLg + AppConstants.spacingMd,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: sharing
                    ? AppColors.brandPrimary.withValues(alpha: 0.12)
                    : Colors.transparent,
              ),
              child: sharing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.brandPrimary,
                      ),
                    )
                  : Icon(
                      Icons.ios_share_rounded,
                      size: AppConstants.spacingLg,
                      color: AppColors.iconGray,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A single tool button. The active tool sits in a filled teal circle with a
/// white glyph; idle tools show a neutral dark-gray glyph.
class _ToolIconButton extends StatelessWidget {
  const _ToolIconButton({
    required this.tool,
    required this.isActive,
    required this.onTap,
  });

  final DrawingTool tool;
  final bool isActive;
  final VoidCallback onTap;

  /// Presentation-layer mapping from domain tool to material icon.
  static IconData _iconFor(DrawingTool tool) => switch (tool) {
    DrawingTool.pen => Icons.draw,
    DrawingTool.brush => Icons.brush,
    DrawingTool.highlighter => Icons.highlight,
    DrawingTool.eraser => Icons.auto_fix_normal,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tool.label,
      button: true,
      selected: isActive,
      child: _ScalePress(
        onTap: onTap,
        child: SizedBox(
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: AppConstants.durationToolbar,
              curve: Curves.easeOutCubic,
              width: AppConstants.spacingLg + AppConstants.spacingMd,
              height: AppConstants.spacingLg + AppConstants.spacingMd,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive ? const Color(0xFF166877) : Colors.transparent,
              ),
              child: AnimatedSwitcher(
                duration: AppConstants.durationFast,
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: Icon(
                  _iconFor(tool),
                  key: ValueKey<bool>(isActive),
                  size: AppConstants.spacingLg,
                  color: isActive ? Colors.white : AppColors.iconGray,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Discrete thin / medium / thick width buttons with live preview dots.
class _WidthSelector extends StatelessWidget {
  const _WidthSelector({
    required this.activeWidth,
    required this.accent,
    required this.onSelect,
  });

  final double activeWidth;

  /// The ink currently selected in the engine; tints the active dot so the
  /// width controls preview the live stroke color.
  final Color accent;

  final ValueChanged<double> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WidthOption(
          width: AppConstants.strokeWidthThin,
          activeWidth: activeWidth,
          accent: accent,
          onTap: () => onSelect(AppConstants.strokeWidthThin),
        ),
        _WidthOption(
          width: AppConstants.strokeWidthMedium,
          activeWidth: activeWidth,
          accent: accent,
          onTap: () => onSelect(AppConstants.strokeWidthMedium),
        ),
        _WidthOption(
          width: AppConstants.strokeWidthThick,
          activeWidth: activeWidth,
          accent: accent,
          onTap: () => onSelect(AppConstants.strokeWidthThick),
        ),
      ],
    );
  }
}

/// A single width option. The preview dot's diameter is derived from the
/// stroke width (4 + 2×width) so the three options read as a clear
/// thin→thick hierarchy. The dot matching [activeWidth] is tinted with the
/// engine's current ink (exactly one dot can be selected — the default
/// width equals the medium preset); the others render as faded grey
/// placeholders.
class _WidthOption extends StatelessWidget {
  const _WidthOption({
    required this.width,
    required this.activeWidth,
    required this.accent,
    required this.onTap,
  });

  final double width;
  final double activeWidth;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isActive = width == activeWidth;

    return Semantics(
      label: 'Stroke width ${width.toInt()}',
      button: true,
      selected: isActive,
      child: _ScalePress(
        onTap: onTap,
        child: SizedBox(
          key: Key('width-${width.toInt()}'),
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: AppConstants.durationFast,
              width: 4 + width * 2,
              height: 4 + width * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive ? accent : Colors.grey.withValues(alpha: 0.4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An undo / redo button.
///
/// While the corresponding history flag is false the button is disabled
/// (`onTap` null) and dimmed to 0.35 opacity, so the state of the history
/// is readable at a glance without stealing attention from the canvas.
class _HistoryButton extends StatelessWidget {
  const _HistoryButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      enabled: enabled,
      child: AnimatedOpacity(
        // Disabled buttons keep their size so the toolbar layout never
        // jumps between states.
        opacity: enabled ? 1 : 0.35,
        duration: AppConstants.durationFast,
        curve: Curves.easeOutCubic,
        child: _ScalePress(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: AppConstants.minTouchTarget,
            height: AppConstants.minTouchTarget,
            child: Icon(
              icon,
              size: AppConstants.spacingLg,
              color: AppColors.iconGray,
            ),
          ),
        ),
      ),
    );
  }
}

/// The clear-canvas button; taps open the confirmation dialog.
class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Clear canvas',
      button: true,
      child: _ScalePress(
        onTap: onTap,
        child: SizedBox(
          key: const Key('clear-button'),
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          child: Icon(
            Icons.delete_outline,
            size: AppConstants.spacingLg,
            color: AppColors.iconGray,
          ),
        ),
      ),
    );
  }
}

/// The current-ink swatch with a contrast-aware palette glyph; taps open the
/// palette dialog.
class _ColorButton extends StatelessWidget {
  const _ColorButton({required this.inkColor, required this.onTap});

  final Color inkColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Choose color',
      button: true,
      child: _ScalePress(
        onTap: onTap,
        child: SizedBox(
          key: const Key('color-button'),
          width: AppConstants.minTouchTarget,
          height: AppConstants.minTouchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: AppConstants.durationFast,
              width: AppConstants.spacingLg,
              height: AppConstants.spacingLg,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: inkColor,
                border: Border.all(color: Colors.black.withValues(alpha: 0.10)),
              ),
              child: Center(
                child: Icon(
                  Icons.palette,
                  size: AppConstants.spacingMd,
                  color: inkColor.computeLuminance() > 0.5
                      ? Colors.black87
                      : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The glass palette sheet: a floating-glass card holding a curated, responsive
/// grid of preset chips, then a custom HSV picker (saturation/value field +
/// hue slider) with a live preview indicator and a pill-shaped **Done** button.
///
/// Predefined chips apply and close immediately via [onSelect]; the custom
/// section previews live via [onPreview] as the user drags, and applies via
/// [onSelect] when **Done** is pressed.
///
/// The preset grid derives its row count from [MediaQuery.sizeOf] — 4-5
/// columns on phones, up to 8 on tablets — while chips keep a fixed 40dp size
/// and the sheet hugs the grid. Safe-area compliance is inherited from
/// [showDialog], which wraps the dialog in a [SafeArea] (`useSafeArea: true`
/// by default), so the glass never slides under an OS gesture bar.
class _ColorPickerSheet extends StatefulWidget {
  const _ColorPickerSheet({
    required this.current,
    required this.onSelect,
    required this.onPreview,
  });

  final Color current;
  final ValueChanged<Color> onSelect;
  final ValueChanged<Color> onPreview;

  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  /// The hue slider's rainbow gradient, clamped to the pure hues.
  static const List<Color> _hueGradient = [
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  /// Preset chip metrics used to derive the responsive grid geometry.
  static const double _chipSize = 40;
  static const double _chipSpacing =
      AppConstants.spacingSm + AppConstants.spacingXs;

  /// Width consumed by the dialog's own insets either side of the sheet.
  static const double _dialogInset = AppConstants.spacingMd;

  /// The number of preset chips that fit one grid row on this screen.
  ///
  /// Computed live from [MediaQuery.sizeOf] so phones show a compact 4-5
  /// column grid while large tablets spread the same 40dp chips across up to
  /// 8 columns — the chips themselves never stretch, only the row count
  /// adapts. Clamped to 4..8 so tiny portrait screens never get a cramped
  /// single-row scramble.
  int _columnsFor(Size viewport) {
    final available =
        (viewport.width - 2 * _dialogInset - 2 * AppConstants.spacingLg - 2)
            .clamp(_chipSize * 4, 640.0);
    return (available / (_chipSize + _chipSpacing)).floor().clamp(4, 8);
  }

  late HSVColor _custom;

  @override
  void initState() {
    super.initState();
    _custom = HSVColor.fromColor(widget.current);
  }

  /// Updates the local custom color and pushes it to the controller so the
  /// ink previews live while the sheet stays open.
  void _preview(HSVColor color) {
    setState(() => _custom = color);
    widget.onPreview(color.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final columns = _columnsFor(viewport);
    // The grid is laid out at exactly `columns × ` chip geometry, and the
    // sheet hugs that grid so the chips keep their fixed 40dp size on every
    // device.
    final gridWidth = columns * _chipSize + (columns - 1) * _chipSpacing;
    final sheetWidth = gridWidth + 2 * AppConstants.spacingLg;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppConstants.cornerRadiusPanel),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowInk,
            blurRadius: AppConstants.spacingLg,
            offset: const Offset(0, AppConstants.spacingSm),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppConstants.cornerRadiusPanel),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: AppConstants.glassBlurSigma,
            sigmaY: AppConstants.glassBlurSigma,
          ),
          child: Container(
            width: sheetWidth,
            padding: const EdgeInsets.all(AppConstants.spacingLg),
            decoration: BoxDecoration(
              color: AppColors.glassWhite,
              borderRadius: BorderRadius.circular(
                AppConstants.cornerRadiusPanel,
              ),
              border: Border.all(color: Colors.black.withValues(alpha: 0.05)),
            ),
            // Transparent Material so inner ink ripples render (clipped by
            // the ClipRRect above).
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SheetSectionLabel('Presets'),
                  const SizedBox(height: AppConstants.spacingSm),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: _chipSpacing,
                      mainAxisSpacing: _chipSpacing,
                      childAspectRatio: 1,
                    ),
                    itemCount: AppColors.palette.length,
                    itemBuilder: (context, index) {
                      final color = AppColors.palette[index];
                      return _DialogSwatch(
                        color: color,
                        selected: color == widget.current,
                        onTap: () => widget.onSelect(color),
                      );
                    },
                  ),
                  const SizedBox(height: AppConstants.spacingMd),
                  const _SheetSectionLabel('Custom'),
                  const SizedBox(height: AppConstants.spacingSm),
                  // The interactive picker box sits squarely in the middle of
                  // the sheet (while the "Custom" label above stays left,
                  // matching the "Presets" label). The hue bar below spans
                  // the full sheet width and is centered by being full-width.
                  SizedBox(
                    width: double.infinity,
                    child: Center(
                      child: _SvPicker(
                        hue: _custom.hue,
                        saturation: _custom.saturation,
                        value: _custom.value,
                        onChanged: _preview,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppConstants.spacingSm),
                  SizedBox(
                    width: double.infinity,
                    child: Center(
                      child: SizedBox(
                        height: 32,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: ClipRRect(
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(AppConstants.cornerRadius),
                                ),
                                child: const DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: _hueGradient,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 20,
                                activeTrackColor: Colors.transparent,
                                inactiveTrackColor: Colors.transparent,
                                thumbColor: Colors.white,
                                overlayColor: Colors.white.withValues(
                                  alpha: 0.25,
                                ),
                              ),
                              child: Slider(
                                key: const Key('hue-slider'),
                                value: _custom.hue,
                                max: 360,
                                onChanged: (hue) =>
                                    _preview(_custom.withHue(hue)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppConstants.spacingMd),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _LivePreview(color: _custom.toColor()),
                      _DoneButton(
                        onTap: () => widget.onSelect(_custom.toColor()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A saturation/value field: a hue-tinted gradient box with rounded corners
/// and an indicator thumb. Tapping or dragging anywhere picks an (s, v) pair
/// for the current hue.
class _SvPicker extends StatelessWidget {
  const _SvPicker({
    required this.hue,
    required this.saturation,
    required this.value,
    required this.onChanged,
  });

  final double hue;
  final double saturation;
  final double value;
  final ValueChanged<HSVColor> onChanged;

  void _update(Offset local, Size size) {
    final s = (local.dx / size.width).clamp(0.0, 1.0);
    final v = (1 - local.dy / size.height).clamp(0.0, 1.0);
    onChanged(HSVColor.fromAHSV(1, hue, s, v));
  }

  @override
  Widget build(BuildContext context) {
    final pure = HSVColor.fromAHSV(1, hue, 1, 1).toColor();

    return Semantics(
      label: 'Pick color saturation and brightness',
      child: GestureDetector(
        key: const Key('sv-picker'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => _update(details.localPosition, context.size!),
        onPanDown: (details) => _update(details.localPosition, context.size!),
        onPanUpdate: (details) => _update(details.localPosition, context.size!),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppConstants.cornerRadius),
            border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppConstants.cornerRadius),
            child: SizedBox(
              width: 220,
              height: 132,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [pure, Colors.black],
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [Colors.white, Colors.transparent],
                      ),
                    ),
                  ),
                  Align(
                    alignment: FractionalOffset(saturation, 1 - value),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 4),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A single preset chip in the palette grid; the selected one shows a
/// contrast-aware check mark, a 2dp ring and a soft halo so the active choice
/// reads at a glance.
class _DialogSwatch extends StatelessWidget {
  const _DialogSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLight = color.computeLuminance() > 0.5;
    final markColor = isLight ? Colors.black87 : Colors.white;

    return Semantics(
      label: 'Preset color',
      button: true,
      selected: selected,
      child: _ScalePress(
        onTap: onTap,
        child: AnimatedContainer(
          key: ValueKey('swatch-${color.toARGB32()}'),
          duration: AppConstants.durationFast,
          curve: Curves.easeOutCubic,
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected
                  ? markColor
                  : Colors.black.withValues(alpha: 0.08),
              width: selected ? 2 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: markColor.withValues(alpha: 0.30),
                      blurRadius: AppConstants.spacingXs,
                      spreadRadius: AppConstants.spacingXs,
                    ),
                  ]
                : null,
          ),
          child: selected
              ? Icon(
                  Icons.check,
                  size: AppConstants.spacingMd,
                  color: markColor,
                )
              : null,
        ),
      ),
    );
  }
}

/// A small uppercase section label for the palette sheet.
class _SheetSectionLabel extends StatelessWidget {
  const _SheetSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: AppColors.iconGray,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.2,
      ),
    );
  }
}

/// The live ink preview: a rounded tile showing the current custom color with
/// a contrast-aware brush glyph, so picking is always grounded in what the
/// next stroke will look like.
class _LivePreview extends StatelessWidget {
  const _LivePreview({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final isLight = color.computeLuminance() > 0.5;
    final glyphColor = isLight ? Colors.black87 : Colors.white;

    return AnimatedContainer(
      key: const Key('custom-color-preview'),
      duration: AppConstants.durationFast,
      curve: Curves.easeOutCubic,
      width: AppConstants.spacingLg + AppConstants.spacingMd,
      height: AppConstants.spacingLg + AppConstants.spacingMd,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppConstants.cornerRadius),
        border: Border.all(color: Colors.black.withValues(alpha: 0.10)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowInk,
            blurRadius: AppConstants.spacingSm,
            offset: const Offset(0, AppConstants.spacingXs),
          ),
        ],
      ),
      child: Center(
        child: Icon(
          Icons.brush_rounded,
          size: AppConstants.spacingMd,
          color: glyphColor,
        ),
      ),
    );
  }
}

/// The polished pill-shaped confirm button for the custom color section.
class _DoneButton extends StatelessWidget {
  const _DoneButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      key: const Key('use-custom-color'),
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.brandPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(
          horizontal: AppConstants.spacingLg,
          vertical: AppConstants.spacingSm + AppConstants.spacingXs,
        ),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
      child: const Text('Done'),
    );
  }
}

/// A short centered handle pill that reads as the panel's drag affordance.
class _DragHandlePill extends StatelessWidget {
  const _DragHandlePill();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: AppConstants.spacingXl,
        height: AppConstants.spacingXs,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppConstants.cornerRadiusSmall),
        ),
      ),
    );
  }
}

/// Subtle pressed / hover scale feedback for panel controls — a lighter,
/// ripple-free alternative to Material ink that keeps the glass look quiet.
///
/// Pressing scales the control down to 0.9 over 100 ms (easeOut), and it
/// springs back to 1.0 on release. When [onTap] is null the child renders
/// inert (no press feedback, no tap recognizer), which is how disabled
/// buttons stay non-interactive.
class _ScalePress extends StatefulWidget {
  const _ScalePress({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_ScalePress> createState() => _ScalePressState();
}

class _ScalePressState extends State<_ScalePress> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: interactive ? (_) => setState(() => _pressed = true) : null,
      onTapUp: interactive ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: interactive ? () => setState(() => _pressed = false) : null,
      child: MouseRegion(
        onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
        onExit: interactive ? (_) => setState(() => _hovered = false) : null,
        child: AnimatedScale(
          scale: (_pressed || _hovered) ? 0.9 : 1.0,
          duration: AppConstants.durationPress,
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}
