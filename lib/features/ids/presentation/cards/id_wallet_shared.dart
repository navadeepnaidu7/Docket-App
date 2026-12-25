import 'package:flutter/material.dart';

import '../../../../core/assets/app_assets.dart';
import '../../../../core/storage/image_payload.dart';
import '../../../../shared/widgets/safe_base64_image.dart';

String formatIdDate(String d) {
  if (d.contains('-')) {
    final p = d.split('-');
    if (p.length == 3) return '${p[2]}/${p[1]}/${p[0]}';
  }
  return d;
}

/// Kept as the ID-side name for [isBase64ImagePayload], which now lives in
/// core so the passport card can share the same rule.
bool isBase64IdImage(String s) => isBase64ImagePayload(s);

// ── Full-screen image viewer ──────────────────────────────────────────────────

class IdCardFullImageViewer extends StatelessWidget {
  const IdCardFullImageViewer({super.key, required this.base64Image});
  final String base64Image;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  child: SafeBase64Image(
                    base64: base64Image,
                    fit: BoxFit.contain,
                    placeholder: const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                      size: 48,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Shared emblem widget ───────────────────────────────────────────────────────
// Uses pre-rasterized PNGs instead of the 437 KB SVG so there is zero
// parse cost. ColorFiltered applies the tint at GPU composition time.
enum IdCardEmblemSize { watermark, header, hologram }

class IdCardEmblemPng extends StatelessWidget {
  const IdCardEmblemPng({super.key, required this.size, required this.color});
  final IdCardEmblemSize size;
  final Color color;

  String get _asset {
    switch (size) {
      case IdCardEmblemSize.watermark:
        return AppAssets.passportEmblemWatermark;
      case IdCardEmblemSize.header:
        return AppAssets.passportEmblemHeader;
      case IdCardEmblemSize.hologram:
        return AppAssets.passportEmblemHologram;
    }
  }

  double get _height {
    switch (size) {
      case IdCardEmblemSize.watermark:
        return 120;
      case IdCardEmblemSize.header:
        return 34;
      case IdCardEmblemSize.hologram:
        return 28;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColorFiltered(
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      child: Image.asset(_asset, height: _height, fit: BoxFit.contain),
    );
  }
}

// ── Aadhaar-specific painters ─────────────────────────────────────────────────

/// The three strokes and the corner fill of [AadhaarCurvesPainter].
typedef AadhaarCurvePalette = ({
  Color outer,
  Color middle,
  Color inner,
  Color corner,
});

/// Draws the soft organic curves of the official Aadhaar card motif.
/// Set [mirrored] to true for the back card (curves from top-left).
class AadhaarCurvesPainter extends CustomPainter {
  const AadhaarCurvesPainter(this.palette, {this.mirrored = false});

  static const AadhaarCurvePalette green = (
    outer: Color(0x1C718B3D),
    middle: Color(0x14A4C264),
    inner: Color(0x10C5D99A),
    corner: Color(0x08718B3D),
  );
  static const AadhaarCurvePalette orange = (
    outer: Color(0x1CF5A623),
    middle: Color(0x14FFAB40),
    inner: Color(0x10FFD180),
    corner: Color(0x08F5A623),
  );

  final AadhaarCurvePalette palette;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    // Every coordinate is a fraction of the card.
    void curve(List<double> p, Color color, double strokeWidth) {
      canvas.drawPath(
        Path()
          ..moveTo(w * p[0], h * p[1])
          ..cubicTo(w * p[2], h * p[3], w * p[4], h * p[5], w * p[6], h * p[7]),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }

    final Path corner = Path();
    if (mirrored) {
      curve([0, 0.25, 0.3, 0.08, 0.55, 0.18, 0.75, 0], palette.outer, 2.5);
      curve([0, 0.40, 0.25, 0.15, 0.48, 0.25, 0.68, 0], palette.middle, 2);
      curve([0, 0.52, 0.18, 0.25, 0.38, 0.32, 0.58, 0], palette.inner, 3);
      corner
        ..moveTo(0, h * 0.15)
        ..cubicTo(w * 0.15, 0, w * 0.3, h * 0.05, w * 0.5, 0)
        ..lineTo(0, 0);
    } else {
      curve([0.35, 1, 0.55, 0.65, 0.75, 0.80, 1, 0.45], palette.outer, 2.5);
      curve([0.45, 1, 0.60, 0.72, 0.78, 0.85, 1, 0.55], palette.middle, 2);
      curve([0.52, 1, 0.66, 0.78, 0.84, 0.90, 1, 0.65], palette.inner, 3);
      corner
        ..moveTo(w * 0.6, h)
        ..cubicTo(w * 0.72, h * 0.82, w * 0.86, h * 0.88, w, h * 0.72)
        ..lineTo(w, h);
    }
    canvas.drawPath(corner..close(), Paint()..color = palette.corner);
  }

  @override
  bool shouldRepaint(covariant AadhaarCurvesPainter old) =>
      old.mirrored != mirrored || old.palette != palette;
}

class IdCardSlideGradient extends GradientTransform {
  const IdCardSlideGradient(this.dx);
  final double dx;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(dx, 0, 0);
}

void showIdCardFullImage(BuildContext context, String base64Image) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black87,
      pageBuilder: (ctx, a1, a2) =>
          IdCardFullImageViewer(base64Image: base64Image),
      transitionsBuilder: (ctx, anim, a2, child) =>
          FadeTransition(opacity: anim, child: child),
      transitionDuration: const Duration(milliseconds: 220),
    ),
  );
}
