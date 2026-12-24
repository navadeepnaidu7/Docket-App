import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// Shared geometry for the borderless card alignment window across all
/// live camera scanners (`CardScanScreen`, `IdScannerScreen`, `MrzScannerScreen`).
///
/// Positioned slightly above exact geometric center (`verticalCenterFactor: 0.47`)
/// so the Apple-style title/instruction block breathes above the window while
/// the shutter dock and secondary action sit comfortably below.
Rect scannerGuideRect(
  Size size, {
  double aspectRatio = 1.586,
  double horizontalInset = 24.0,
  double verticalCenterFactor = 0.47,
}) {
  if (size.isEmpty) return Rect.zero;
  final double maxW = (size.width - horizontalInset * 2).clamp(1.0, size.width);
  final double maxH = size.height * 0.44;
  double frameW = maxW;
  double frameH = frameW / aspectRatio;
  if (frameH > maxH) {
    frameH = maxH;
    frameW = frameH * aspectRatio;
  }
  final double left = (size.width - frameW) * 0.5;
  final double top = (size.height * verticalCenterFactor) - (frameH * 0.5);
  return Rect.fromLTWH(left, top, frameW, frameH);
}

/// Returns the upright (`width / height`) aspect ratio of [controller]'s preview
/// matching how it renders in portrait (or landscape if the device rotates).
double uprightCameraAspectRatio(CameraController controller, Size screenSize) {
  final double raw = controller.value.aspectRatio;
  if (raw <= 0) return screenSize.aspectRatio;
  final bool screenPortrait = screenSize.height >= screenSize.width;
  // CameraController.value.aspectRatio is always reported in sensor landscape
  // (width > height, e.g. 4/3 or 16/9). Invert it in portrait.
  if (screenPortrait && raw > 1.0) return 1.0 / raw;
  if (!screenPortrait && raw < 1.0) return 1.0 / raw;
  return raw;
}

/// Renders a [CameraPreview] with deterministic `BoxFit.cover` geometry so the
/// viewfinder never stretches cards and matches [cropCardFromCameraPhoto] 1:1.
class ScannerCameraView extends StatelessWidget {
  const ScannerCameraView({super.key, required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    final double previewAspect = uprightCameraAspectRatio(controller, screen);
    final double previewW = 1000.0;
    final double previewH = previewW / previewAspect;

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewW,
          height: previewH,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

/// Result of isolating the aligned card out of a full-frame camera still.
class CroppedCardCapture {
  const CroppedCardCapture({
    required this.image,
    required this.pngBytes,
    required this.aspectRatio,
    this.tempPath,
  });

  /// Ready-to-render GPU image (FBO-backed from `Picture.toImage`).
  /// Caller owns and must call [dispose] when done.
  final ui.Image image;

  /// Clean PNG bytes of the cropped card only.
  final Uint8List pngBytes;

  /// Aspect ratio (`width / height`) of the cropped card.
  final double aspectRatio;

  /// Optional ephemeral temp file containing [pngBytes] for ML Kit or storage.
  final String? tempPath;
}

/// Crops strictly the aligned card cutout out of a full camera still photo,
/// matching [ScannerCameraView]'s `BoxFit.cover` projection 1:1.
///
/// Uses Flutter's native codec (`ui.instantiateImageCodecWithSize`) so EXIF
/// orientation is baked in C++ in ~25ms and the crop happens directly on GPU.
/// Never logs image data or paths.
Future<CroppedCardCapture?> cropCardFromCameraPhoto({
  required String sourcePath,
  required Size screenSize,
  double aspectRatio = 1.586,
  double horizontalInset = 24.0,
  double verticalCenterFactor = 0.47,
  double bleedFraction = 0.025,
  int maxOutputWidth = 1400,
  bool writeTempFile = false,
  String tempPrefix = 'card_crop',
}) async {
  if (screenSize.isEmpty) return null;
  final Uint8List rawBytes = await File(sourcePath).readAsBytes();
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(
    rawBytes,
  );
  final ui.Codec codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (int width, int height) {
      if (width <= 0 || height <= 0) {
        return const ui.TargetImageSize(width: 1, height: 1);
      }
      final double scale = math.min(1.0, 2400.0 / math.max(width, height));
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );

  ui.Image? decoded;
  try {
    final ui.FrameInfo frame = await codec.getNextFrame();
    decoded = frame.image;
    final double imgW = decoded.width.toDouble();
    final double imgH = decoded.height.toDouble();
    if (imgW <= 1 || imgH <= 1) return null;

    // Exact BoxFit.cover mapping from screen space to upright image pixels.
    final double coverScale = math.max(
      screenSize.width / imgW,
      screenSize.height / imgH,
    );
    final double renderedW = imgW * coverScale;
    final double renderedH = imgH * coverScale;
    final double ox = (screenSize.width - renderedW) * 0.5;
    final double oy = (screenSize.height - renderedH) * 0.5;

    final Rect cutout = scannerGuideRect(
      screenSize,
      aspectRatio: aspectRatio,
      horizontalInset: horizontalInset,
      verticalCenterFactor: verticalCenterFactor,
    );

    final double bleedX = cutout.width * bleedFraction;
    final double bleedY = cutout.height * bleedFraction;
    final Rect padded = Rect.fromLTRB(
      cutout.left - bleedX,
      cutout.top - bleedY,
      cutout.right + bleedX,
      cutout.bottom + bleedY,
    );

    final double srcLeft = ((padded.left - ox) / coverScale).clamp(0.0, imgW - 2);
    final double srcTop = ((padded.top - oy) / coverScale).clamp(0.0, imgH - 2);
    final double srcRight = ((padded.right - ox) / coverScale).clamp(
      srcLeft + 2,
      imgW,
    );
    final double srcBottom = ((padded.bottom - oy) / coverScale).clamp(
      srcTop + 2,
      imgH,
    );

    final Rect srcRect = Rect.fromLTRB(srcLeft, srcTop, srcRight, srcBottom);
    final double cropScale = math.min(1.0, maxOutputWidth / srcRect.width);
    final int outW = math.max(2, (srcRect.width * cropScale).round());
    final int outH = math.max(2, (srcRect.height * cropScale).round());

    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas canvas = Canvas(
      rec,
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    );
    canvas.drawImageRect(
      decoded,
      srcRect,
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final ui.Picture picture = rec.endRecording();
    final ui.Image fboCropped = await picture.toImage(outW, outH);
    picture.dispose();

    final ByteData? byteData;
    try {
      byteData = await fboCropped.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      fboCropped.dispose();
    }
    if (byteData == null) return null;
    final Uint8List pngBytes = byteData.buffer.asUint8List();

    // Decode from PNG bytes so the returned ui.Image is host-backed (matching
    // ScanMorphStage & ScannerCardBloomOverlay's `decodedSamplerFlipY` on both
    // Impeller Vulkan and OpenGLES backends).
    final ui.Image cropped = await decodeImageFromList(pngBytes);

    String? tempPath;
    if (writeTempFile) {
      final String stamp = DateTime.now().microsecondsSinceEpoch.toString();
      tempPath = '${Directory.systemTemp.path}/${tempPrefix}_$stamp.png';
      await File(tempPath).writeAsBytes(pngBytes, flush: true);
    }

    return CroppedCardCapture(
      image: cropped,
      pngBytes: pngBytes,
      aspectRatio: outW / outH,
      tempPath: tempPath,
    );
  } finally {
    decoded?.dispose();
    codec.dispose();
  }
}

/// Copies a picked gallery photo into a private ephemeral temp file so any
/// downstream cleanup (`File.delete()`) never touches the user's original copy.
Future<String> copyPickedImageToTemp(
  String sourcePath, {
  String prefix = 'scan_pick',
}) async {
  final Uint8List bytes = await File(sourcePath).readAsBytes();
  final int dot = sourcePath.lastIndexOf('.');
  final String ext =
      dot >= 0 && dot > sourcePath.lastIndexOf(Platform.pathSeparator)
      ? sourcePath.substring(dot)
      : '.jpg';
  final String stamp = DateTime.now().microsecondsSinceEpoch.toString();
  final String dest = '${Directory.systemTemp.path}/${prefix}_$stamp$ext';
  await File(dest).writeAsBytes(bytes, flush: true);
  return dest;
}
