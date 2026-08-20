// lib/features/drawing/data/services/export_service.dart
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/stroke.dart';
import '../../painters/finished_strokes_painter.dart';

/// Rasterizes a drawing to a PNG and hands it to the platform share sheet.
///
/// The on-screen finished layer renders through [FinishedStrokesPainter], and
/// so does this service — the exported pixels are guaranteed to match what
/// the user sees on the canvas.
///
/// ## Off-screen rendering pipeline
///
/// ```text
/// strokes ──► PictureRecorder ─► Canvas ─► FinishedStrokesPainter
///     │                                        │ (same painter as
///     │                                        │  the live canvas)
///     │                                        ▼
///     │                              Picture.endRecording()
///     │                                        │
///     │                                        ▼
///     └─────────────────► Picture.toImage(canvasSize) ─► toByteData(PNG)
///                                                          │
///                                                          ▼
///                                      temp file ──► save or share
///                                                        │
///                          ┌─────────────────────────────┴──────────────┐
///                          ▼                                            ▼
///              Gal.putImage (gallery)                  SharePlus share sheet
/// ```
///
/// `Picture.toImage` rasterizes off-screen at the same logical size as the
/// on-screen canvas, so the export is a 1:1 pixel replica of the drawing.
/// [Image.dispose] is always called on the rasterized image once the bytes
/// have been extracted, so the export never leaks GPU memory.
///
/// The two output actions are deliberately separated: saving to the gallery
/// and opening the share sheet are mutually exclusive ([exportAndShare]'s
/// [saveToGalleryOnly] flag selects exactly one), so a single tap never
/// produces both a gallery copy and a share sheet.
class ExportService {
  const ExportService();

  /// Renders [strokes] over [backgroundColor] at [canvasSize] (logical
  /// pixels), writes the PNG to a temporary file and then performs exactly
  /// one of the two actions, decided by [saveToGalleryOnly]:
  ///
  /// * `true`  — commits the image to the device's photo gallery via
  ///   `package:gal` ([Gal.putImage]). On Android this lands in Photos / the
  ///   Gallery app directly; no share sheet is involved.
  /// * `false` — opens the OS share sheet for the PNG with a "Created with
  ///   Burush" message; nothing is written to the gallery.
  ///
  /// [revision] mirrors the finished-layer revision at export time; the
  /// painter ignores it for rasterization (it only drives `shouldRepaint` on
  /// the live layer) but it documents the exact snapshot being exported.
  Future<void> exportAndShare({
    required List<Stroke> strokes,
    required int revision,
    required Size canvasSize,
    required Color backgroundColor,
    required bool saveToGalleryOnly,
  }) async {
    final bytes = await _renderPng(
      strokes: strokes,
      revision: revision,
      canvasSize: canvasSize,
      backgroundColor: backgroundColor,
    );
    final file = await _writeTempPng(bytes);
    if (saveToGalleryOnly) {
      // requestAccess prompts for the write permission on Android API 28 and
      // below, and is a no-op permission-wise on newer versions.
      if (await Gal.requestAccess()) {
        await Gal.putImage(file.path);
      }
    } else {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: 'Created with Burush 🎨',
        ),
      );
    }
  }

  /// Rasterizes the drawing into a PNG byte buffer.
  Future<Uint8List> _renderPng({
    required List<Stroke> strokes,
    required int revision,
    required Size canvasSize,
    required Color backgroundColor,
  }) async {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & canvasSize, Paint()..color = backgroundColor);
    FinishedStrokesPainter(
      strokes: strokes,
      revision: revision,
      // The same color was just painted as the canvas backdrop, so eraser
      // strokes inside the drawing blend into the exported background.
      paperColor: backgroundColor,
    ).paint(canvas, canvasSize);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      canvasSize.width.ceil(),
      canvasSize.height.ceil(),
    );
    try {
      final data = await image.toByteData(format: ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Persists [bytes] to a uniquely named file in the app's temporary
  /// directory, ready to be handed to the share sheet.
  Future<File> _writeTempPng(Uint8List bytes) async {
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/burush_sketch_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    return file.writeAsBytes(bytes, flush: true);
  }
}
