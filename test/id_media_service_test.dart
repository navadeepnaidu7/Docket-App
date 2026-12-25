import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:docket/features/ids/application/id_media_service.dart';
import 'package:flutter_test/flutter_test.dart';

const int _w = 200;
const int _h = 120;

/// Red is the column and green is twice the row, so any output pixel says
/// exactly where in the source it was sampled from.
Future<Uint8List> _coordinatePng() async {
  final Uint8List rgba = Uint8List(_w * _h * 4);
  for (int y = 0, o = 0; y < _h; y++) {
    for (int x = 0; x < _w; x++, o += 4) {
      rgba[o] = x;
      rgba[o + 1] = y * 2;
      rgba[o + 2] = 77;
      rgba[o + 3] = 255;
    }
  }
  final Completer<ui.Image> done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    _w,
    _h,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  final ui.Image image = await done.future;
  final ByteData png = (await image.toByteData(
    format: ui.ImageByteFormat.png,
  ))!;
  image.dispose();
  return png.buffer.asUint8List();
}

Future<(int, int, Uint8List)> _decode(Uint8List png) async {
  final ui.Codec codec = await ui.instantiateImageCodec(png);
  final ui.Image image = (await codec.getNextFrame()).image;
  final ByteData raw = (await image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  ))!;
  final result = (image.width, image.height, raw.buffer.asUint8List());
  image.dispose();
  codec.dispose();
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Every output pixel must sample the point between the four corners that
  /// its own position describes.
  Future<void> expectRectified(
    List<ui.Offset> corners, {
    required int width,
    required int height,
  }) async {
    final Uint8List result = await rectifyIdImage((
      await _coordinatePng(),
      corners,
    ));
    final (int w, int h, Uint8List rgba) = await _decode(result);
    expect((w, h), (width, height));
    double worst = 0;
    for (int y = 0; y < h; y++) {
      final double v = y / (h - 1);
      for (int x = 0; x < w; x++) {
        final double u = x / (w - 1);
        final ui.Offset at = ui.Offset.lerp(
          ui.Offset.lerp(corners[0], corners[1], u),
          ui.Offset.lerp(corners[3], corners[2], u),
          v,
        )!;
        final int o = (y * w + x) * 4;
        for (final double off in <double>[
          rgba[o] - at.dx * (_w - 1),
          rgba[o + 1] - at.dy * (_h - 1) * 2,
          rgba[o + 2] - 77.0,
          rgba[o + 3] - 255.0,
        ]) {
          if (off.abs() > worst) worst = off.abs();
        }
      }
    }
    expect(worst, lessThanOrEqualTo(1.01));
  }

  test('a skewed quad is flattened to the size of its longer edges', () async {
    // Longest top/bottom edge 159.2 px, longest side edge about 97 px.
    await expectRectified(
      const <ui.Offset>[
        ui.Offset(0.10, 0.05),
        ui.Offset(0.90, 0.10),
        ui.Offset(0.95, 0.90),
        ui.Offset(0.20, 0.85),
      ],
      width: 159,
      height: 97,
    );
  });

  test('an axis-aligned crop keeps its pixels in place', () async {
    await expectRectified(
      const <ui.Offset>[
        ui.Offset(0.25, 0.25),
        ui.Offset(0.75, 0.25),
        ui.Offset(0.75, 0.80),
        ui.Offset(0.25, 0.80),
      ],
      width: 100,
      height: 65,
    );
  });

  test('a quad touching the image edge reads no pixel outside it', () async {
    await expectRectified(
      const <ui.Offset>[
        ui.Offset(0, 0),
        ui.Offset(1, 0),
        ui.Offset(1, 1),
        ui.Offset(0.3, 1),
      ],
      width: 199,
      height: 133,
    );
  });

  test('a tiny selection is still at least 64 pixels on each side', () async {
    await expectRectified(
      const <ui.Offset>[
        ui.Offset(0.40, 0.40),
        ui.Offset(0.50, 0.40),
        ui.Offset(0.50, 0.50),
        ui.Offset(0.40, 0.50),
      ],
      width: 64,
      height: 64,
    );
  });

  test('untouched corners return the original bytes', () async {
    final Uint8List png = await _coordinatePng();
    final Uint8List result = await rectifyIdImage((
      png,
      const <ui.Offset>[
        ui.Offset.zero,
        ui.Offset(1, 0),
        ui.Offset(1, 1),
        ui.Offset(0, 1),
      ],
    ));
    expect(result, same(png));
  });

  test('an unreadable image fails rather than returning blank pixels', () {
    expect(
      () async => rectifyIdImage((
        Uint8List.fromList(List<int>.filled(64, 7)),
        const <ui.Offset>[
          ui.Offset(0.1, 0.1),
          ui.Offset(0.9, 0.1),
          ui.Offset(0.9, 0.9),
          ui.Offset(0.1, 0.9),
        ],
      )),
      throwsA(anything),
    );
  });

  test('the quality hint survives bytes no codec can read', () async {
    expect(
      await idImageQualityFast(Uint8List.fromList(List<int>.filled(64, 7))),
      'Check that all text is readable.',
    );
  });
}
