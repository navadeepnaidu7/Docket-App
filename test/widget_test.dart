import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

    await tester.pumpWidget(
      const ProviderScope(child: DocketApp(hasSeenOnboarding: false)),
    );

    // The intro waits up to 1.5s for artwork, then plays for about 2.3s;
    // the copy is built from the first frame, before it fades in.
    await pumpUntilFound(tester, find.text('Get started'), maxAttempts: 60);
    // A tap during the intro only skips it; let it finish first.
    for (int i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.text('Get started'));
    for (int i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Locked to\nthis phone.'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Not now'), findsOneWidget);
  });
}
