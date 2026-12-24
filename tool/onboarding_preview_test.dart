// flutter test --no-pub tool/onboarding_preview_test.dart
// Writes review frames to build/onboarding-preview. Pass
// --dart-define=FILM=true to walk the whole flow at 30 fps instead.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:docket/features/onboarding/presentation/graphite/graphite_brands.dart';
import 'package:docket/features/onboarding/presentation/graphite/graphite_onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const bool film = bool.fromEnvironment('FILM');
const double ratio = film ? 1.6 : 1;

void main() {
  testWidgets('onboarding frames', (WidgetTester tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final Directory out = Directory('build/onboarding-preview');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(411, 911)
      ..padding = const FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      for (final FontWeight w in <FontWeight>[
        FontWeight.w400,
        FontWeight.w500,
        FontWeight.w600,
        FontWeight.w700,
      ]) {
        GoogleFonts.geist(fontWeight: w);
      }
      await GoogleFonts.pendingFonts();
      await GraphiteBrand.precache();
      await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
            rootBundle.load(
              'packages/cupertino_icons/assets/CupertinoIcons.ttf',
            ),
          ))
          .load();
    });

    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: key,
          child: GraphiteOnboarding(onSignIn: () async => true, onEnter: () {}),
        ),
      ),
    );

    Future<void> shoot(String name) => tester.runAsync(() async {
      final ui.Image image =
          await (key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: ratio);
      final ByteData? png = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      File('${out.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });

    Future<void> advance(int page) => tester.tap(
      find.text(switch (page) {
        0 => 'Get Started',
        5 => 'Continue without an account',
        _ => 'Continue',
      }),
    );

    if (film) {
      const List<double> stay = <double>[7.2, 6.2, 7.4, 6, 15, 3.6, 5.5];
      int frame = 0;
      for (int page = 0; page < stay.length; page++) {
        for (int i = 0; i < stay[page] * 30; i++) {
          await tester.pump(const Duration(microseconds: 33333));
          await shoot('f${(frame++).toString().padLeft(5, '0')}');
        }
        if (page < stay.length - 1) {
          await advance(page);
        }
      }
      return;
    }

    const List<List<int>> shots = <List<int>>[
      <int>[5, 12, 20, 30, 42, 50, 56, 68],
      <int>[2, 4, 8, 14, 22, 26, 30, 42],
      <int>[2, 4, 10, 16, 22, 32, 40, 60],
      <int>[2, 4, 10, 18, 21, 28, 32, 46],
      // Connection, first handoff, each active pass and the return to the first.
      <int>[8, 13, 18, 22, 25, 27, 30, 37, 51, 61, 89, 118, 142],
      <int>[2, 4, 16],
      <int>[2, 4, 10, 18, 26, 29, 34, 50],
    ];
    for (int page = 0; page < shots.length; page++) {
      for (int i = 1; i <= shots[page].last; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (shots[page].contains(i)) {
          await shoot('p${page}_${i.toString().padLeft(3, '0')}');
        }
      }
      if (page < shots.length - 1) {
        await advance(page);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
