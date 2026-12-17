import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:docket/app.dart';

/// Pumps in bounded steps until [finder] matches.
///
/// Never use `pumpAndSettle` on these screens. The onboarding background and
/// the save celebration drive repeating animations, so the frame queue is
/// never empty and `pumpAndSettle` spins until its own ten-minute timeout —
/// which hangs the whole suite, not just the test that called it.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration step = const Duration(milliseconds: 100),
  int maxAttempts = 40,
}) async {
  for (int attempt = 0; attempt < maxAttempts; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(step);
  }
  fail(
    'Timed out waiting for $finder after '
    '$maxAttempts pumps of ${step.inMilliseconds}ms',
  );
}

// Dashboard startup, interrupted loads and tab-switch stress are covered in
// dashboard_startup_test.dart. Its optional warm-up is cancellable and does
// not depend on the scheduler reaching an idle window.

void main() {
  testWidgets('Onboarding opens and advances past its first step', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues(<String, Object>{});

    // Bundled faces decode off the fake clock; finish that before pumping.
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
      const ProviderScope(child: DocketApp(hasSeenOnboarding: false)),
    );

    // The controls fade in over the first second and a half.
    await pumpUntilFound(tester, find.text('Get Started'));
    for (int i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.text('Get Started'));
    for (int i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Only on This Phone'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Not Now'), findsOneWidget);
  });
}
