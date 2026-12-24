import 'dart:async';

import 'package:docket/core/theme/app_theme.dart';
import 'package:docket/features/passport/presentation/passport_prompt_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  const MethodChannel channel = MethodChannel('com.docket/nfc_passport');

  // Title and body are one paragraph.
  Finder title(String text) =>
      find.textContaining('$text\n', findRichText: true);

  // The illustration never stops, so pumpAndSettle would never return.
  Future<void> wait(WidgetTester tester, int ms) async {
    for (int i = 0; i < ms; i += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Opens the e-passport flow and types the three details the chip needs.
  Future<void> toChip(
    WidgetTester tester, {
    required Future<Object?> Function() read,
    Size size = const Size(390, 844),
    List<String>? log,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      MethodCall call,
    ) async {
      log?.add(call.method);
      return call.method == 'startNfcRead' ? read() : null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.runAsync(() async {
      for (final FontWeight w in const <FontWeight>[
        FontWeight.w400,
        FontWeight.w500,
        FontWeight.w600,
        FontWeight.w700,
      ]) {
        GoogleFonts.geist(fontWeight: w);
      }
      await GoogleFonts.pendingFonts();
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const PassportPromptScreen(kind: PassportKind.ePassport),
        ),
      ),
    );
    await wait(tester, 600);
    expect(title('Add Your Passport'), findsOneWidget);

    await tester.tap(find.text('Enter Details Manually'));
    await wait(tester, 800);
    await tester.enterText(find.byType(EditableText).last, 'Z3456789');
    await tester.tap(find.text('Continue'));
    await wait(tester, 800);
    await tester.enterText(find.byType(EditableText).last, '01011990');
    await wait(tester, 800);
    await tester.enterText(find.byType(EditableText).last, '01012032');
    await wait(tester, 800);
  }

  testWidgets('a chip read lands on review with the chip values', (
    WidgetTester tester,
  ) async {
    await toChip(
      tester,
      read: () async => <String, Object>{
        'firstName': 'ASHA',
        'lastName': 'RAO',
        'nationality': 'IND',
        'gender': 'F',
      },
    );
    // The read starts on arrival, and a success moves on by itself.
    expect(title('Chip Read'), findsOneWidget);
    await wait(tester, 2200);
    expect(title('Ready to Add'), findsOneWidget);
    expect(find.text('Read from the chip'), findsOneWidget);
    expect(find.text('ASHA RAO'), findsOneWidget);
    expect(find.text('1 Jan 1990'), findsOneWidget);
    expect(find.text('Female'), findsOneWidget);
  });

  testWidgets('a failed unlock offers the details, then retries', (
    WidgetTester tester,
  ) async {
    await toChip(
      tester,
      read: () async => throw PlatformException(code: 'BAC_FAILED'),
    );
    expect(title('The Chip Did Not Unlock'), findsOneWidget);

    await tester.tap(find.text('Check My Details'));
    await wait(tester, 800);
    expect(title('Passport Number'), findsOneWidget);
  });

  testWidgets('back while waiting stops the read and returns a step', (
    WidgetTester tester,
  ) async {
    final List<String> calls = <String>[];
    await toChip(tester, read: () => Completer<Object?>().future, log: calls);
    expect(title('Place Phone on Back Cover'), findsOneWidget);
    expect(find.text('Start Reading'), findsNothing);

    await tester.binding.handlePopRoute();
    await wait(tester, 800);
    expect(calls, contains('stopNfcRead'));
    expect(title('Expiry Date'), findsOneWidget);
  });

  testWidgets('skipping the chip asks for what it would have read', (
    WidgetTester tester,
  ) async {
    await toChip(
      tester,
      read: () => Completer<Object?>().future,
      size: const Size(320, 568),
    );
    await tester.tap(find.text('Skip the Chip'));
    await wait(tester, 800);
    expect(title('Your Name'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
