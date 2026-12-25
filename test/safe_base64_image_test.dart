import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:docket/core/wallet/wallet_startup.dart';
import 'package:docket/shared/widgets/safe_base64_image.dart';

/// A 1x1 transparent PNG.
const String _validPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAC'
    'hwGA60e6kgAAAABJRU5ErkJggg==';

Future<String> _png(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF336699), BlendMode.src);
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  return base64Encode(data.buffer.asUint8List());
}

Future<void> _mount(WidgetTester tester, String payload) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SafeBase64Image(
            base64: payload,
            width: 40,
            height: 40,
            placeholder: const Icon(Icons.person_rounded),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('prepared portrait is the same cache entry on its first build', (
    tester,
  ) async {
    final large = _validPng + List.filled(70 * 1024, ' ').join();
    final prepared = await tester.runAsync(
      () => SafeBase64Image.prepare(large),
    );
    await _mount(tester, large);
    final image = tester.widget<Image>(find.byType(Image));
    expect(
      await image.image.obtainKey(ImageConfiguration.empty),
      await prepared!.obtainKey(ImageConfiguration.empty),
    );
    SafeBase64Image.clearPrepared();
  });

  testWidgets('the launch warm-up leaves nothing to decode on first build', (
    tester,
  ) async {
    final String portrait = (await tester.runAsync(() => _png(300, 384)))!;
    await tester.runAsync(
      () async => warmWalletImage((await SafeBase64Image.prepare(portrait))!),
    );
    final int decoded = imageCache.currentSize;
    await _mount(tester, portrait);
    // Painted on the first frame, before any codec could have run.
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(imageCache.currentSize, decoded);
    SafeBase64Image.clearPrepared();
  });

  testWidgets('sized portraits decode small and unsized ones in full', (
    tester,
  ) async {
    final String large = (await tester.runAsync(() => _png(1500, 2000)))!;
    final String small = (await tester.runAsync(() => _png(300, 384)))!;

    Future<(int, int)> decodedSize(String payload, {double? width}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SafeBase64Image(
            key: UniqueKey(),
            base64: payload,
            width: width,
          ),
        ),
      );
      for (int i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        final Iterable<RawImage> raw = tester.widgetList(find.byType(RawImage));
        final ui.Image? image = raw.isEmpty ? null : raw.single.image;
        if (image != null) return (image.width, image.height);
      }
      fail('The portrait never decoded.');
    }

    expect(await decodedSize(large, width: 68), (480, 640));
    expect(await decodedSize(large), (1500, 2000));
    expect(await decodedSize(small, width: 68), (300, 384));
  });

  testWidgets('large decode completes without overwriting a newer payload', (
    WidgetTester tester,
  ) async {
    // Trailing whitespace preserves the PNG while exercising the isolate path.
    final large = _validPng + List.filled(70 * 1024, ' ').join();
    await _mount(tester, large);
    expect(find.byType(Image), findsNothing);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);

    await _mount(tester, '$large ');
    await _mount(tester, '');
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders the image when the payload decodes', (
    WidgetTester tester,
  ) async {
    await _mount(tester, _validPng);

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsNothing);
  });

  // The whole point of the widget. base64Decode throws a FormatException on
  // input like this, and a throw inside build takes down the entire wallet --
  // one corrupt record used to mean no cards at all.
  testWidgets('falls back to the placeholder on a malformed payload', (
    WidgetTester tester,
  ) async {
    await _mount(tester, 'not base64 !!!');

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  // What the passport card did on every MRZ-scanned record: `imagePath` held a
  // filesystem path, and it was handed straight to base64Decode.
  testWidgets('a filesystem path does not throw', (WidgetTester tester) async {
    await _mount(tester, '/data/user/0/com.example.docket/cache/capture.jpg');

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
  });

  testWidgets('an empty payload shows the placeholder', (
    WidgetTester tester,
  ) async {
    await _mount(tester, '');

    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('re-decodes when the payload changes', (
    WidgetTester tester,
  ) async {
    await _mount(tester, '');
    expect(find.byType(Image), findsNothing);

    await _mount(tester, _validPng);
    expect(find.byType(Image), findsOneWidget);
  });
}
