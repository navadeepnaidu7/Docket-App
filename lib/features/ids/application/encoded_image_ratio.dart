import 'dart:typed_data';
import 'dart:ui' as ui;

/// Width over height read from the image header, without decoding any pixels.
///
/// For images that already sit upright, such as the PNGs `normaliseIdImage`
/// writes; a camera original may still carry its rotation in EXIF.
Future<double> encodedImageRatio(Uint8List bytes) async {
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(
    bytes,
  );
  try {
    final ui.ImageDescriptor image = await ui.ImageDescriptor.encoded(buffer);
    try {
      return image.width / image.height;
    } finally {
      image.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
