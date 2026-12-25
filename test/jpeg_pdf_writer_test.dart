import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:docket/features/ids/application/id_media_service.dart';
import 'package:docket/features/ids/application/id_share_service.dart';
import 'package:docket/features/ids/application/jpeg_pdf_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

/// A JPEG whose top half is [top] and bottom half is [bottom].
Uint8List _jpeg(int width, int height, ui.Color top, ui.Color bottom) {
  final Uint8List rgba = Uint8List(width * height * 4);
  for (int y = 0, o = 0; y < height; y++) {
    final int argb = (y < height ~/ 2 ? top : bottom).toARGB32();
    for (int x = 0; x < width; x++) {
      rgba[o++] = argb >> 16 & 0xFF;
      rgba[o++] = argb >> 8 & 0xFF;
      rgba[o++] = argb & 0xFF;
      rgba[o++] = 0xFF;
    }
  }
  return encodeRawRgbaToJpeg((rgba, width, height, 92));
}

const ui.Color _red = ui.Color(0xFFD02020);
const ui.Color _green = ui.Color(0xFF20A040);
const ui.Color _blue = ui.Color(0xFF2040C0);
const ui.Color _sand = ui.Color(0xFFE0C080);

void main() {
  final List<Uint8List> jpegs = <Uint8List>[
    _jpeg(320, 200, _red, _green),
    _jpeg(210, 297, _blue, _sand),
    _jpeg(161, 97, _green, _red),
  ];

  test('writes one page per JPEG with exact dimensions and no metadata', () {
    final Uint8List bytes = writeJpegPdf(jpegs);
    final String text = latin1.decode(bytes);

    expect(text, startsWith('%PDF-1.4\n%'));
    expect(text, endsWith('%%EOF\n'));
    expect(RegExp(r'/Type /Page\b').allMatches(text), hasLength(3));
    expect(text, contains('/Type /Pages /Count 3 /Kids [3 0 R 6 0 R 9 0 R]'));
    expect(
      RegExp(
        r'/Width (\d+) /Height (\d+) /ColorSpace /DeviceRGB '
        r'/BitsPerComponent 8 /Filter /DCTDecode /Length (\d+)',
      ).allMatches(text).map((m) => m.groups(<int>[1, 2, 3]).join('x')),
      <String>[
        '320x200x${jpegs[0].length}',
        '210x297x${jpegs[1].length}',
        '161x97x${jpegs[2].length}',
      ],
    );
    expect(
      RegExp(
        r'/MediaBox \[0 0 595 ([\d.]+)\]',
      ).allMatches(text).map((m) => double.parse(m[1]!)),
      <Matcher>[
        closeTo(595 * 200 / 320, 0.0001),
        closeTo(595 * 297 / 210, 0.0001),
        closeTo(595 * 97 / 161, 0.0001),
      ],
    );
    for (final String key in <String>['/Info', '/Producer', '/Metadata']) {
      expect(text, isNot(contains(key)));
    }
  });

  test('cross-reference offsets and stream lengths are byte exact', () {
    final Uint8List bytes = writeJpegPdf(jpegs);
    final String text = latin1.decode(bytes);

    final int xref = int.parse(
      RegExp(r'startxref\n(\d+)\n%%EOF\n$').firstMatch(text)![1]!,
    );
    expect(text.substring(xref), startsWith('xref\n0 12\n'));
    final int table = xref + 'xref\n0 12\n'.length;
    expect(text.substring(table, table + 20), '0000000000 65535 f \n');
    for (int id = 1; id < 12; id++) {
      final String entry = text.substring(
        table + id * 20,
        table + (id + 1) * 20,
      );
      expect(entry, matches(r'^\d{10} 00000 n \n$'));
      final int offset = int.parse(entry.substring(0, 10));
      expect(text.substring(offset), startsWith('$id 0 obj\n'));
    }
    expect(
      text.substring(table + 12 * 20),
      startsWith('trailer\n<< /Size 12 /Root 1 0 R >>\n'),
    );

    final List<RegExpMatch> streams = RegExp(
      r'/Length (\d+) >>\nstream\n',
    ).allMatches(text).toList();
    expect(streams, hasLength(6));
    for (int i = 0; i < streams.length; i++) {
      final int end = streams[i].end + int.parse(streams[i][1]!);
      expect(text.substring(end), startsWith('\nendstream\nendobj\n'));
      if (i.isOdd) {
        expect(bytes.sublist(streams[i].end, end), jpegs[i ~/ 2]);
      }
    }
  });

  test('a grayscale frame after other segments is still found', () {
    final Uint8List gray = Uint8List.fromList(<int>[
      0xFF, 0xD8, // SOI
      0xFF, 0xE1, 0x00, 0x04, 0xFF, 0xC0, // APP1 holding a decoy SOF0
      0xFF, 0xC4, 0x00, 0x03, 0x00, // DHT shares the SOF range
      0xFF, 0xFF, 0xC2, 0x00, 0x0B, 8, // Padding, then progressive SOF2
      0x01, 0x02, 0x03, 0x04, 1, 1, 0x11, 0,
      0xFF, 0xD9,
    ]);
    expect(
      latin1.decode(writeJpegPdf(<Uint8List>[gray])),
      contains('/Width 772 /Height 258 /ColorSpace /DeviceGray'),
    );
  });

  test('anything but a readable JPEG is refused', () {
    for (final List<int> bytes in <List<int>>[
      <int>[],
      <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0],
      jpegs.first.sublist(0, 20),
    ]) {
      expect(
        () => writeJpegPdf(<Uint8List>[Uint8List.fromList(bytes)]),
        throwsFormatException,
      );
    }
  });

  test('PDFium opens and rasterises every page', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    final PdfDocument document = await openIdPdf(await buildRedactedPdf(jpegs));
    addTearDown(document.dispose);
    expect(document.pages, hasLength(3));
    const List<(double, ui.Color, ui.Color)> expected =
        <(double, ui.Color, ui.Color)>[
          (320 / 200, _red, _green),
          (210 / 297, _blue, _sand),
          (161 / 97, _green, _red),
        ];
    for (int i = 0; i < 3; i++) {
      final PdfPage page = document.pages[i];
      final (double ratio, ui.Color top, ui.Color bottom) = expected[i];
      expect(page.width, closeTo(595, 0.01));
      expect(page.width / page.height, closeTo(ratio, 0.001));

      final PdfImage image = (await page.render(
        fullWidth: 200,
        fullHeight: 200 / ratio,
        backgroundColor: 0xFFFFFFFF,
      ))!;
      addTearDown(image.dispose);
      void expectColor(double x, double y, ui.Color color) {
        final int o =
            ((y * image.height).floor() * image.width +
                (x * image.width).floor()) *
            4;
        final int argb = color.toARGB32();
        expect(
          image.pixels.sublist(o, o + 3), // BGR
          <Matcher>[
            closeTo(argb & 0xFF, 6),
            closeTo(argb >> 8 & 0xFF, 6),
            closeTo(argb >> 16 & 0xFF, 6),
          ],
          reason: 'page ${i + 1} at $x, $y',
        );
      }

      // Right way up, and bleeding to every edge.
      for (final double x in <double>[0.01, 0.5, 0.985]) {
        expectColor(x, 0.02, top);
        expectColor(x, 0.4, top);
        expectColor(x, 0.6, bottom);
        expectColor(x, 0.98, bottom);
      }
    }
  });
}
