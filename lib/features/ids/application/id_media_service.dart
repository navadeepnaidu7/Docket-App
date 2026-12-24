import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../domain/attachment_limits.dart';

/// Owns only this import's private, short-lived files. Never deletes picker files.
class IdImportSession {
  Directory? _directory;
  bool _closed = false;
  Future<Directory> _dir() async {
    if (_closed) throw StateError('Import closed');
    final existing = _directory;
    if (existing != null) return existing;
    final created = await Directory(
      '${(await getTemporaryDirectory()).path}/id_imports',
    ).create(recursive: true).then((root) => root.createTemp('session-'));
    if (_closed) {
      await created.delete();
      throw StateError('Import closed');
    }
    _directory = created;
    return created;
  }

  Future<File> keepOriginal(File input) async {
    final size = await input.length();
    if (size <= 0 ||
        size > kMaxAttachmentSizeBytes ||
        kindForExtension(input.path) == null) {
      throw const FormatException('Choose an image or PDF up to 25 MB.');
    }
    final handle = await input.open();
    late String extension;
    try {
      final header = await handle.read(1024);
      final text = String.fromCharCodes(header);
      if (text.contains('%PDF-')) {
        extension = 'pdf';
      } else if (header.length > 8 && header[0] == 0x89 && header[1] == 0x50) {
        extension = 'png';
      } else if (header.length > 3 && header[0] == 0xFF && header[1] == 0xD8) {
        extension = 'jpg';
      } else if (header.length > 12 && text.substring(8, 12) == 'WEBP') {
        extension = 'webp';
      } else if (header.length > 12 &&
          text.substring(4, 8) == 'ftyp' &&
          ['heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1'].any(text.contains)) {
        extension = 'heic';
      } else {
        throw const FormatException(
          'This file is not a supported image or PDF.',
        );
      }
    } finally {
      await handle.close();
    }
    final dir = await _dir();
    return input.copy(
      '${dir.path}/original-${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
  }

  Future<File> workingImage(Uint8List bytes) async {
    final dir = await _dir();
    return File(
      '${dir.path}/working-${DateTime.now().microsecondsSinceEpoch}.png',
    ).writeAsBytes(bytes, flush: true);
  }

  Future<void> close() async {
    _closed = true;
    final dir = _directory;
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {
        /* Next startup sweeps stale sessions. */
      }
    }
  }

  static Future<void> sweepStale() async {
    final root = Directory(
      '${(await getTemporaryDirectory()).path}/id_imports',
    );
    if (!await root.exists()) return;
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    await for (final entity in root.list()) {
      if ((await entity.stat()).modified.isBefore(cutoff)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          /* Best effort. */
        }
      }
    }
  }
}

Future<PdfDocument> openIdPdf(
  Uint8List bytes, {
  PdfPasswordProvider? passwordProvider,
}) async {
  await pdfrxFlutterInitialize();
  return PdfDocument.openData(
    bytes,
    sourceName: 'private-document',
    passwordProvider: passwordProvider,
  );
}

Future<Uint8List> rasterIdPage(PdfPage page, {int longEdge = 1800}) async {
  if (page.width <= 0 || page.height <= 0) {
    throw const FormatException('Invalid page size');
  }
  final scale = longEdge / math.max(page.width, page.height);
  final rendered = await page.render(
    fullWidth: math.max(1, page.width * scale),
    fullHeight: math.max(1, page.height * scale),
    backgroundColor: 0xFFFFFFFF,
  );
  if (rendered == null) throw const FormatException('Could not read PDF page');
  try {
    final image = await rendered.createImage();
    try {
      return (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    rendered.dispose();
  }
}

Future<(Uint8List, double)> rasterIdPageJpeg(
  PdfPage page, {
  int longEdge = 1600,
  int quality = 92,
}) async {
  if (page.width <= 0 || page.height <= 0) {
    throw const FormatException('Invalid page size');
  }
  final double ratio = page.width / page.height;
  final scale = longEdge / math.max(page.width, page.height);
  final rendered = await page.render(
    fullWidth: math.max(1, page.width * scale),
    fullHeight: math.max(1, page.height * scale),
    backgroundColor: 0xFFFFFFFF,
  );
  if (rendered == null) throw const FormatException('Could not read PDF page');
  try {
    final int w = rendered.width;
    final int h = rendered.height;
    // Copy raw BGRA pixels out before disposing rendered, then encode JPEG
    // directly in an isolate without GPU PNG encode + pure-Dart PNG decode.
    final Uint8List bgra = Uint8List.fromList(rendered.pixels);
    final Uint8List jpg = await compute(_encodeRawBgraToJpeg, (
      bgra,
      w,
      h,
      quality,
    ));
    return (jpg, ratio);
  } finally {
    rendered.dispose();
  }
}

Uint8List _encodeRawBgraToJpeg((Uint8List, int, int, int) input) {
  final (bgra, w, h, quality) = input;
  final decoded = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: bgra.buffer,
    bytesOffset: bgra.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return img.encodeJpg(decoded, quality: quality);
}

Uint8List encodeRawRgbaToJpeg((Uint8List, int, int, int) input) {
  final (rgba, w, h, quality) = input;
  final decoded = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(decoded, quality: quality);
}

Future<Uint8List> normaliseIdImage(
  Uint8List bytes, {
  int longEdge = 2200,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  // Let Flutter own the descriptor and buffer lifetime. Disposing the descriptor
  // before getNextFrame completes can invalidate the asynchronous native decode.
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (width <= 0 || height <= 0 || width * height > 100000000) {
        throw const FormatException(
          'This image is too large to process. Choose a smaller copy.',
        );
      }
      final scale = math.min(1.0, longEdge / math.max(width, height));
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final ui.Image decoded = frame.image;
      final int w = decoded.width;
      final int h = decoded.height;
      // Fast path: native codec already produced an image within longEdge.
      // Skips a 1.5-4s pure-Dart PNG decode + resize + re-encode roundtrip.
      if (math.max(w, h) <= longEdge) {
        return (await decoded.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
      }
      // Portrait EXIF rotation exceeded longEdge: downscale on GPU directly.
      final double scale = longEdge / math.max(w, h);
      final int tw = math.max(1, (w * scale).round());
      final int th = math.max(1, (h * scale).round());
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        decoded,
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final resized = await picture.toImage(tw, th);
      picture.dispose();
      try {
        return (await resized.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
      } finally {
        resized.dispose();
      }
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// True when the four normalised corners are untouched identity bounds.
bool isIdentityRectifyCorners(List<ui.Offset> corners) {
  if (corners.length != 4) return false;
  const eps = 1e-4;
  return (corners[0].dx).abs() < eps &&
      (corners[0].dy).abs() < eps &&
      (corners[1].dx - 1).abs() < eps &&
      (corners[1].dy).abs() < eps &&
      (corners[2].dx - 1).abs() < eps &&
      (corners[2].dy - 1).abs() < eps &&
      (corners[3].dx).abs() < eps &&
      (corners[3].dy - 1).abs() < eps;
}

/// Four corners are normalised clockwise: top-left, top-right, bottom-right, bottom-left.
Uint8List rectifyIdImage((Uint8List, List<ui.Offset>) input) {
  if (isIdentityRectifyCorners(input.$2)) {
    return input.$1;
  }
  final image = img.decodeImage(input.$1)!;
  final p = input.$2
      .map(
        (v) => img.Point(v.dx * (image.width - 1), v.dy * (image.height - 1)),
      )
      .toList();
  double distance(img.Point a, img.Point b) =>
      math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
  final width = math
      .max(distance(p[0], p[1]), distance(p[3], p[2]))
      .round()
      .clamp(64, 2200);
  final height = math
      .max(distance(p[0], p[3]), distance(p[1], p[2]))
      .round()
      .clamp(64, 2200);
  return img.encodePng(
    img.copyRectify(
      image,
      topLeft: p[0],
      topRight: p[1],
      bottomRight: p[2],
      bottomLeft: p[3],
      toImage: img.Image(width: width, height: height),
      interpolation: img.Interpolation.linear,
    ),
  );
}

/// Fast native-codec quality check: decodes directly at <=320px via Skia/Impeller
/// and computes Laplacian edge energy + glare directly on raw RGBA bytes.
Future<String> idImageQualityFast(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        if (width <= 0 || height <= 0) {
          return const ui.TargetImageSize(width: 1, height: 1);
        }
        final scale = math.min(1.0, 320.0 / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final int w = frame.image.width;
        final int h = frame.image.height;
        final raw = await frame.image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (raw == null) return 'Check that all text is readable.';
        return _qualityFromRgba(raw.buffer.asUint8List(), w, h);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return compute(idImageQuality, bytes);
  }
}

String _qualityFromRgba(Uint8List rgba, int w, int h) {
  if (w < 3 || h < 3) {
    return 'Check names and numbers carefully after scanning.';
  }
  final int pixelCount = w * h;
  final Float32List lum = Float32List(pixelCount);
  var glare = 0;
  for (var y = 0; y < h; y++) {
    final int row = y * w;
    for (var x = 0; x < w; x++) {
      final int idx = row + x;
      final int off = idx << 2;
      final int r = rgba[off];
      final int g = rgba[off + 1];
      final int b = rgba[off + 2];
      lum[idx] = 0.299 * r + 0.587 * g + 0.114 * b;
      if (y > 0 && y < h - 1 && x > 0 && x < w - 1 && r > 250 && g > 250 && b > 250) {
        glare++;
      }
    }
  }
  var edges = 0.0;
  final int count = (w - 2) * (h - 2);
  for (var y = 1; y < h - 1; y++) {
    final int row = y * w;
    for (var x = 1; x < w - 1; x++) {
      final int idx = row + x;
      final double lap =
          4.0 * lum[idx] -
          lum[idx - 1] -
          lum[idx + 1] -
          lum[idx - w] -
          lum[idx + w];
      edges += lap < 0 ? -lap : lap;
    }
  }
  if (count > 0 && edges / count < 4) {
    return 'Text may be soft. Check focus before continuing.';
  }
  if (count > 0 && glare / count > .55) {
    return 'Check bright areas for glare hiding text.';
  }
  return 'Check names and numbers carefully after scanning.';
}

String idImageQuality(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return 'Check that all text is readable.';
  final image = img.copyResize(
    decoded,
    width: decoded.width >= decoded.height
        ? math.min(320, decoded.width)
        : null,
    height: decoded.height > decoded.width
        ? math.min(320, decoded.height)
        : null,
  );
  final rgba = image.convert(numChannels: 4).toUint8List();
  return _qualityFromRgba(rgba, image.width, image.height);
}
