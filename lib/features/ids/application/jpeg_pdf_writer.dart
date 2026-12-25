import 'dart:convert';
import 'dart:typed_data';

/// Writes a PDF 1.4 file with one full-bleed page per JPEG in [pages].
///
/// Pages are [pageWidth] points wide and as tall as their picture needs. The
/// JPEG bytes are embedded untouched, and nothing else is written: no text
/// layer, annotations, dates, producer or other document metadata.
Uint8List writeJpegPdf(List<Uint8List> pages, {int pageWidth = 595}) {
  final BytesBuilder out = BytesBuilder(copy: false);
  final List<int> offsets = <int>[];
  void text(String value) => out.add(latin1.encode(value));
  void object(String dictionary, [Uint8List? stream]) {
    offsets.add(out.length);
    text('${offsets.length} 0 obj\n$dictionary\n');
    if (stream != null) {
      text('stream\n');
      out.add(stream);
      text('\nendstream\n');
    }
    text('endobj\n');
  }

  // The second line marks the file as binary for transfer tools.
  text('%PDF-1.4\n%âãÏÓ\n');
  // Objects 1 and 2, then a page, its content and its image for every JPEG.
  object('<< /Type /Catalog /Pages 2 0 R >>');
  final String kids = <String>[
    for (int i = 0; i < pages.length; i++) '${3 + i * 3} 0 R',
  ].join(' ');
  object('<< /Type /Pages /Count ${pages.length} /Kids [$kids] >>');
  for (final Uint8List jpeg in pages) {
    final (:int width, :int height, :String colorSpace) = _readFrame(jpeg);
    final String pageHeight = (pageWidth * height / width).toStringAsFixed(4);
    final int id = offsets.length + 1;
    object(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageWidth $pageHeight] '
      '/Resources << /XObject << /Im0 ${id + 2} 0 R >> >> '
      '/Contents ${id + 1} 0 R >>',
    );
    final Uint8List draw = latin1.encode(
      'q $pageWidth 0 0 $pageHeight 0 0 cm /Im0 Do Q',
    );
    object('<< /Length ${draw.length} >>', draw);
    object(
      '<< /Type /XObject /Subtype /Image /Width $width /Height $height '
      '/ColorSpace /$colorSpace /BitsPerComponent 8 /Filter /DCTDecode '
      '/Length ${jpeg.length} >>',
      jpeg,
    );
  }

  final int xref = out.length;
  final int size = offsets.length + 1;
  // Every cross-reference entry is exactly 20 bytes, line ending included.
  text('xref\n0 $size\n0000000000 65535 f \n');
  for (final int offset in offsets) {
    text('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  text('trailer\n<< /Size $size /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.takeBytes();
}

/// Reads the size and channels from the JPEG's start-of-frame segment.
({int width, int height, String colorSpace}) _readFrame(Uint8List jpeg) {
  final ByteData data = ByteData.sublistView(jpeg);
  if (jpeg.length > 4 && data.getUint16(0) == 0xFFD8) {
    int at = 2;
    while (at + 9 < jpeg.length && jpeg[at] == 0xFF) {
      final int marker = jpeg[at + 1];
      if (marker == 0xFF) {
        at++; // Padding before a marker.
        continue;
      }
      // C4, C8 and CC share the range but are not frame headers.
      if (marker >= 0xC0 &&
          marker <= 0xCF &&
          !const <int>{0xC4, 0xC8, 0xCC}.contains(marker)) {
        final int height = data.getUint16(at + 5);
        final int width = data.getUint16(at + 7);
        final String? space = switch (jpeg[at + 9]) {
          1 => 'DeviceGray',
          3 => 'DeviceRGB',
          _ => null,
        };
        if (jpeg[at + 4] != 8 || width == 0 || height == 0 || space == null) {
          break;
        }
        return (width: width, height: height, colorSpace: space);
      }
      at += 2 + data.getUint16(at + 2);
    }
  }
  throw const FormatException('This page is not a supported JPEG.');
}
