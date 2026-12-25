// flutter test --no-pub tool/passport_flow_preview_test.dart
// Writes the passport add flow, step by step, to build/passport-flow-preview.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:docket/core/theme/app_theme.dart';
import 'package:docket/features/passport/presentation/passport_prompt_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('passport flow frames', (WidgetTester tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory out = Directory('build/passport-flow-preview');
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
        if (w != FontWeight.w400) GoogleFonts.inter(fontWeight: w);
        GoogleFonts.robotoMono(fontWeight: w);
      }
      await GoogleFonts.pendingFonts();
      for (final (String family, String path) in <(String, String)>[
        (
          'packages/cupertino_icons/CupertinoIcons',
          'packages/cupertino_icons/assets/CupertinoIcons.ttf',
        ),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        try {
          await (FontLoader(family)..addFont(rootBundle.load(path))).load();
        } catch (_) {}
      }
    });

    final GlobalKey key = GlobalKey();
    // The illustrations never stop, so time moves in fixed steps.
    Future<void> wait(int ms) async {
      for (int i = 0; i < ms; i += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> shoot(String name, {int after = 0}) async {
      await wait(after);
      await tester.runAsync(() async {
        final ui.Image image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final ByteData? png = await image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        image.dispose();
        File(
          '${out.path}/$name.png',
        ).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    // The chip read, answered however the shot needs.
    String chip = 'wait';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.docket/nfc_passport'),
      (MethodCall call) async {
        if (call.method != 'startNfcRead') return null;
        switch (chip) {
          case 'fail':
            throw PlatformException(code: 'BAC_FAILED');
          case 'ok':
            return <String, Object>{
              'firstName': 'ASHA',
              'lastName': 'RAO',
              'nationality': 'IND',
              'gender': 'F',
            };
          default:
            await Completer<void>().future;
            return null;
        }
      },
    );

    Future<void> type(String text) async {
      await tester.enterText(find.byType(EditableText).last, text);
      await wait(1200);
    }

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: RepaintBoundary(
            key: key,
            child: const PassportPromptScreen(kind: PassportKind.ePassport),
          ),
        ),
      ),
    );
    await shoot('01_start_a', after: 500);
    await shoot('01_start_b', after: 900);
    await shoot('01_start_c', after: 700);
    await shoot('01_start_d', after: 1400);
    await tester.tap(find.text('Enter Details Manually'));
    for (int i = 0; i < 8; i++) {
      await shoot('t1_$i', after: 80);
    }
    await shoot('02_number', after: 600);
    await type('Z3456789');
    await tester.tap(find.text('Continue'));
    await wait(1200);
    await shoot('03_dob');
    await type('01011990');
    await shoot('04_expiry');
    // The read starts by itself and waits.
    await tester.enterText(find.byType(EditableText).last, '01012032');
    for (int i = 0; i < 8; i++) {
      await shoot('t2_$i', after: 80);
    }
    await shoot('05_chip_a', after: 100);
    await shoot('05_chip_b', after: 700);
    await shoot('05_chip_c', after: 1600);
    await shoot('06_waiting', after: 1800);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(1200);
    chip = 'fail';
    await tester.tap(find.text('Continue'));
    await shoot('07_failed', after: 1400);
    chip = 'ok';
    await tester.tap(find.text('Try Again'));
    await shoot('08_done', after: 900);
    await wait(560);
    for (int i = 0; i < 8; i++) {
      await shoot('t3_$i', after: 80);
    }
    await shoot('09_review', after: 1000);

    // A small screen with the keyboard up.
    tester.view
      ..physicalSize = const Size(360, 700)
      ..viewInsets = const FakeViewPadding(bottom: 300);
    await tester.tap(find.text('Number'));
    await shoot('10_keyboard', after: 1400);
  });
}
