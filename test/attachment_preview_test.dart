import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:docket/features/ids/domain/id_attachment.dart';
import 'package:docket/features/ids/presentation/attachments/attachment_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> _cameraSizedFixture() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(4000, 3000);
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

Future<Size> _decodeSize(ImageProvider provider) async {
  final size = Completer<Size>();
  final stream = provider.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((info, _) {
    size.complete(
      Size(info.image.width.toDouble(), info.image.height.toDouble()),
    );
    info.dispose();
  }, onError: size.completeError);
  stream.addListener(listener);
  try {
    return await size.future.timeout(const Duration(seconds: 10));
  } finally {
    stream.removeListener(listener);
  }
}

void main() {
  testWidgets(
    '12 MP originals decode at preview size and keep their aspect ratio',
    (tester) async {
      final bytes = (await tester.runAsync(_cameraSizedFixture))!;
      final file = IdAttachment(
        kind: IdAttachmentKind.image,
        fileName: 'fixture.enc',
        sizeBytes: bytes.length,
      );
      Future<Size?> preview(Size slot, BoxFit fit) async {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 3),
            child: Center(
              child: SizedBox.fromSize(
                size: slot,
                child: AttachmentPreview(
                  attachment: file,
                  resolveBytes: (_) async => bytes,
                  fit: fit,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final provider = tester.widget<Image>(find.byType(Image)).image;
        return tester.runAsync(() => _decodeSize(provider));
      }

      expect(
        await preview(const Size(320, 216), BoxFit.contain),
        const Size(864, 648),
      );
      expect(
        await preview(const Size(86, 54), BoxFit.cover),
        const Size(516, 387),
      );
    },
  );
}
