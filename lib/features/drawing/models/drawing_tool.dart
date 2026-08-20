// lib/features/drawing/models/drawing_tool.dart
import 'dart:ui';

/// The set of drawing instruments the app offers.
///
/// Each tool carries the rendering properties that define its character:
///
/// * [opacity]         — the alpha multiplier applied to the stroke color
///   (1.0 = fully opaque ink, lower values = translucent/washy strokes).
/// * [strokeCap]       — how the ends of the stroke line are shaped.
/// * [blendMode]       — how the stroke composites against the canvas and any
///   strokes beneath it (e.g. a highlighter uses [BlendMode.multiply] so that
///   overlapping passes darken, exactly like a real marker).
/// * [widthMultiplier] — the stroke-width factor relative to the toolbar's
///   selected width (a brush draws wider, a highlighter much wider).
///
/// The enum itself is the single source of truth for tool behavior, so the
/// painters and the controller never hard-code per-tool magic numbers.
enum DrawingTool {
  /// A crisp, fully opaque pen with rounded ends and the standard width.
  ///
  /// The baseline instrument: exact, deliberate ink at exactly the width
  /// the user picked.
  pen(
    label: 'Pen',
    opacity: 1.0,
    strokeCap: StrokeCap.round,
    blendMode: BlendMode.srcOver,
    widthMultiplier: 1.0,
  ),

  /// A softer, wetter brush: translucent, rounded and 1.5× the selected
  /// width, so strokes read as broad washes of color.
  brush(
    label: 'Brush',
    opacity: 0.7,
    strokeCap: StrokeCap.round,
    blendMode: BlendMode.srcOver,
    widthMultiplier: 1.5,
  ),

  /// A transparent highlighter-style marker: square ends, 3× width and
  /// [BlendMode.multiply], so overlapping passes build up darker — natural
  /// for shading or layering color.
  highlighter(
    label: 'Highlighter',
    opacity: 0.4,
    strokeCap: StrokeCap.square,
    blendMode: BlendMode.multiply,
    widthMultiplier: 3.0,
  ),

  /// A simulated eraser that paints over the canvas with the paper's
  /// background color: fully opaque, rounded ends and 2.5× the selected
  /// width, so a sweep comfortably clears whatever it crosses.
  ///
  /// The painters substitute [paperColor] (the live canvas surface) for the
  /// stroke's captured ink, which is both highly performant (no special
  /// compositing) and identical on the live canvas and in exports.
  eraser(
    label: 'Eraser',
    opacity: 1.0,
    strokeCap: StrokeCap.round,
    blendMode: BlendMode.srcOver,
    widthMultiplier: 2.5,
  );

  const DrawingTool({
    required this.label,
    required this.opacity,
    required this.strokeCap,
    required this.blendMode,
    required this.widthMultiplier,
  });

  /// Human-readable tool name (used by the toolbar's tool buttons).
  final String label;

  /// Alpha multiplier (0.0–1.0) applied on top of the stroke color.
  final double opacity;

  /// Shape of the ends of strokes drawn with this tool.
  final StrokeCap strokeCap;

  /// How this tool's strokes composite with what is already on the canvas.
  final BlendMode blendMode;

  /// Factor applied to the toolbar's selected width: a tool's effective
  /// stroke width is `selectedWidth × widthMultiplier`.
  final double widthMultiplier;
}
