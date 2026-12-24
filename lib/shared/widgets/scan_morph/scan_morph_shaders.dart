import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Compiles and caches the fragment programs used by `ScanMorphStage`, and
/// probes the active GPU backend once to detect whether `FragmentShader`
/// image samplers flip Y relative to `Canvas.drawImage`.
///
/// On Impeller OpenGLES (e.g. Adreno fallback devices), offscreen FBO images
/// from `RenderRepaintBoundary.toImage()` sample upside-down in GLSL unless
/// flipped, while Impeller Vulkan/Metal and Skia sample top-down. Measuring
/// directly against `Canvas.drawImage` handles every backend automatically
/// without device allowlists.
class ScanMorphShaders {
  ScanMorphShaders._();

  static const String scanBeamAsset = 'assets/shaders/document_scan_beam.frag';
  static const String portalMorphAsset =
      'assets/shaders/portal_morph_transition.frag';
  static const String cardBloomAsset = 'assets/shaders/card_bloom_veil.frag';

  static Future<ScanMorphProgramBundle?>? _pending;
  static ScanMorphProgramBundle? _cached;

  static ScanMorphProgramBundle? get cached => _cached;

  static Future<ScanMorphProgramBundle?> warmUp() {
    if (_cached != null) return Future<ScanMorphProgramBundle?>.value(_cached);
    return _pending ??= _load();
  }

  static Future<ScanMorphProgramBundle?> _load() async {
    try {
      final results = await Future.wait<ui.FragmentProgram>(
        <Future<ui.FragmentProgram>>[
          ui.FragmentProgram.fromAsset(scanBeamAsset),
          ui.FragmentProgram.fromAsset(portalMorphAsset),
          ui.FragmentProgram.fromAsset(cardBloomAsset),
        ],
      );
      final ui.FragmentProgram scanProgram = results[0];
      final ui.FragmentProgram portalProgram = results[1];
      final ui.FragmentProgram cardBloomProgram = results[2];

      final bool fboFlipY = await _probeFboSamplerFlipY(scanProgram);
      final bool decodedFlipY = await _probeDecodedSamplerFlipY(scanProgram);
      final ui.Image placeholder = await _createPlaceholderImage();

      _cached = ScanMorphProgramBundle(
        scanBeam: scanProgram,
        portalMorph: portalProgram,
        cardBloom: cardBloomProgram,
        placeholderImage: placeholder,
        fboSamplerFlipY: fboFlipY,
        decodedSamplerFlipY: decodedFlipY,
      );
      return _cached;
    } catch (_) {
      _pending = null;
      return null;
    }
  }

  /// Probes whether an FBO-rendered image (`Picture.toImage`, identical path to
  /// `RenderRepaintBoundary.toImage`) is Y-flipped when read by a fragment
  /// shader compared to normal `Canvas.drawImage`.
  static Future<bool> _probeFboSamplerFlipY(
    ui.FragmentProgram scanProgram,
  ) async {
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas c = Canvas(rec, const Rect.fromLTWH(0, 0, 4, 4));
    c.drawRect(
      const Rect.fromLTWH(0, 0, 4, 2),
      Paint()..color = const Color(0xFFFF0000),
    );
    c.drawRect(
      const Rect.fromLTWH(0, 2, 4, 2),
      Paint()..color = const Color(0xFF0000FF),
    );
    final ui.Picture pic = rec.endRecording();
    final ui.Image src = await pic.toImage(4, 4);
    pic.dispose();
    try {
      return await _measureFlipRelativeToDrawImage(scanProgram, src);
    } finally {
      src.dispose();
    }
  }

  /// Probes whether a host-uploaded pixel image (`decodeImageFromPixels`, same
  /// upload path as decoded camera/gallery JPEGs/PNGs) is Y-flipped by a
  /// fragment shader compared to `Canvas.drawImage`.
  static Future<bool> _probeDecodedSamplerFlipY(
    ui.FragmentProgram scanProgram,
  ) async {
    // 4x4 RGBA8888: top 2 rows pure red, bottom 2 rows pure blue.
    final Uint8List pixels = Uint8List(4 * 4 * 4);
    for (int y = 0; y < 4; y++) {
      for (int x = 0; x < 4; x++) {
        final int o = (y * 4 + x) * 4;
        if (y < 2) {
          pixels[o] = 255;
          pixels[o + 1] = 0;
          pixels[o + 2] = 0;
          pixels[o + 3] = 255;
        } else {
          pixels[o] = 0;
          pixels[o + 1] = 0;
          pixels[o + 2] = 255;
          pixels[o + 3] = 255;
        }
      }
    }
    final Completer<ui.Image> completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      4,
      4,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final ui.Image src = await completer.future;
    try {
      return await _measureFlipRelativeToDrawImage(scanProgram, src);
    } finally {
      src.dispose();
    }
  }

  static Future<bool> _measureFlipRelativeToDrawImage(
    ui.FragmentProgram scanProgram,
    ui.Image src,
  ) async {
    // 1. Reference output using standard Canvas.drawImage.
    final ui.PictureRecorder refRec = ui.PictureRecorder();
    final Canvas refCanvas = Canvas(refRec, const Rect.fromLTWH(0, 0, 4, 4));
    refCanvas.drawImage(src, Offset.zero, Paint());
    final ui.Picture refPic = refRec.endRecording();
    final ui.Image refImg = await refPic.toImage(4, 4);
    refPic.dispose();

    // 2. Shader output sampling `src` with uFlipY = 0.0 and zero glow/boxes.
    final ui.FragmentShader shader = scanProgram.fragmentShader();
    shader
      ..setFloat(0, 4) // uSize.x
      ..setFloat(1, 4) // uSize.y
      ..setFloat(2, 0) // uDocRect.x
      ..setFloat(3, 0) // uDocRect.y
      ..setFloat(4, 4) // uDocRect.w
      ..setFloat(5, 4) // uDocRect.h
      ..setFloat(6, 0) // uCornerRadius
      ..setFloat(7, 2) // uScanY (past bottom)
      ..setFloat(8, 0) // uTime
      ..setFloat(9, 0) // uBeamIntensity
      ..setFloat(10, 0) // uEnhance
      ..setFloat(11, 0); // uBoxCount
    for (int i = 12; i < 36; i++) {
      shader.setFloat(i, 0);
    }
    shader
      ..setFloat(36, 0) // uFlipY = 0
      ..setImageSampler(0, src);

    final ui.PictureRecorder shRec = ui.PictureRecorder();
    final Canvas shCanvas = Canvas(shRec, const Rect.fromLTWH(0, 0, 4, 4));
    shCanvas.drawRect(
      const Rect.fromLTWH(0, 0, 4, 4),
      Paint()..shader = shader,
    );
    final ui.Picture shPic = shRec.endRecording();
    final ui.Image shImg = await shPic.toImage(4, 4);
    shPic.dispose();
    shader.dispose();

    try {
      final ByteData? refBytes = await refImg.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final ByteData? shBytes = await shImg.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (refBytes == null || shBytes == null) return false;
      // Sample interior pixel (x=1, y=1) where docMask is strictly 1.0.
      const int offset = (1 * 4 + 1) * 4;
      final bool refTopIsRed =
          refBytes.getUint8(offset) > refBytes.getUint8(offset + 2);
      final bool shTopIsRed =
          shBytes.getUint8(offset) > shBytes.getUint8(offset + 2);
      return refTopIsRed != shTopIsRed;
    } finally {
      refImg.dispose();
      shImg.dispose();
    }
  }

  static Future<ui.Image> _createPlaceholderImage() async {
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas c = Canvas(rec, const Rect.fromLTWH(0, 0, 2, 2));
    c.drawRect(
      const Rect.fromLTWH(0, 0, 2, 2),
      Paint()..color = const Color(0xFF000000),
    );
    final ui.Picture pic = rec.endRecording();
    final ui.Image img = await pic.toImage(2, 2);
    pic.dispose();
    return img;
  }
}

class ScanMorphProgramBundle {
  const ScanMorphProgramBundle({
    required this.scanBeam,
    required this.portalMorph,
    required this.cardBloom,
    required this.placeholderImage,
    required this.fboSamplerFlipY,
    required this.decodedSamplerFlipY,
  });

  final ui.FragmentProgram scanBeam;
  final ui.FragmentProgram portalMorph;
  final ui.FragmentProgram cardBloom;

  /// App-lifetime 2x2 dummy image bound when a shader's sampler is inactive.
  final ui.Image placeholderImage;

  /// True when offscreen FBO images (`toImage()`) sample upside-down in GLSL.
  final bool fboSamplerFlipY;

  /// True when decoded host-memory images sample upside-down in GLSL.
  final bool decodedSamplerFlipY;
}
