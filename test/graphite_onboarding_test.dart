import 'package:docket/features/onboarding/presentation/graphite/graphite_onboarding.dart';
import 'package:docket/features/onboarding/presentation/graphite/graphite_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  int signIns = 0;
  int skips = 0;

  // The illustrations never stop, so pumpAndSettle would never return.
  Future<void> wait(WidgetTester tester, int ms) async {
    for (int i = 0; i < ms; i += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double text = 1,
    bool reduceMotion = false,
  }) async {
    signIns = 0;
    skips = 0;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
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
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              disableAnimations: reduceMotion,
            ),
            child: GraphiteOnboarding(
              onSignIn: () => signIns++,
              onSkipSignIn: () => skips++,
            ),
          ),
        ),
      ),
    );
    await wait(tester, 1600);
  }

  Finder title(int page) => find.text(graphitePages[page].title);

  testWidgets('Continue visits every page and ends on sign in', (
    WidgetTester tester,
  ) async {
    await open(tester);
    expect(title(0), findsOneWidget);
    for (int page = 1; page < graphitePages.length; page++) {
      await tester.tap(find.text(page == 1 ? 'Get Started' : 'Continue'));
      await wait(tester, 1200);
      expect(title(page), findsOneWidget);
      expect(title(page - 1), findsNothing);
      if (graphitePages[page].scene == GraphiteScene.order) {
        // Let the passes cycle back to the first brand, then leave mid-turn.
        await tester.pump(const Duration(seconds: 13));
        await wait(tester, 1250);
        expect(title(page), findsOneWidget);
        expect(find.text('Continue').hitTestable(), findsOneWidget);
      }
    }
    await tester.tap(find.text('Continue with Google'));
    await tester.tap(find.text('Not Now'));
    expect((signIns, skips), (1, 1));
  });

  testWidgets('Skip goes straight to sign in and Back undoes it', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Get Started'));
    await wait(tester, 1200);
    await tester.tap(find.text('Skip'));
    for (int i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(title(2), findsNothing);
    }
    expect(title(5), findsOneWidget);

    await tester.binding.handlePopRoute();
    await wait(tester, 1200);
    expect(title(1), findsOneWidget);
  });

  testWidgets('Swiping turns pages and a short drag springs back', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.drag(title(0), const Offset(-60, 0));
    await wait(tester, 1200);
    expect(title(0), findsOneWidget);

    await tester.drag(title(0), const Offset(-220, 0));
    await wait(tester, 1200);
    expect(title(1), findsOneWidget);

    await tester.fling(title(1), const Offset(120, 0), 1200);
    await wait(tester, 1200);
    expect(title(0), findsOneWidget);
  });

  for (final (Size size, double text) in <(Size, double)>[
    (const Size(320, 568), 1),
    (const Size(360, 640), 2),
    (const Size(800, 1280), 1),
  ]) {
    testWidgets('Every page lays out at ${size.width}x${size.height} '
        'with ${text}x text', (WidgetTester tester) async {
      await open(tester, size: size, text: text);
      for (int page = 1; page < graphitePages.length; page++) {
        await tester.tap(find.text(page == 1 ? 'Get Started' : 'Continue'));
        await wait(tester, 1200);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Not Now').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('Back works as the connections turn into passes', (
    WidgetTester tester,
  ) async {
    await open(tester);
    final int order = graphitePages.indexWhere(
      (GraphitePage page) => page.scene == GraphiteScene.order,
    );
    for (int page = 1; page <= order; page++) {
      await tester.tap(find.text(page == 1 ? 'Get Started' : 'Continue'));
      await wait(tester, 1200);
    }
    expect(title(order), findsOneWidget);
    await wait(tester, 1050);
    await tester.binding.handlePopRoute();
    await wait(tester, 1200);
    expect(title(order - 1), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reduced motion still turns pages', (WidgetTester tester) async {
    await open(tester, reduceMotion: true);
    for (int page = 1; page < graphitePages.length; page++) {
      await tester.tap(find.text(page == 1 ? 'Get Started' : 'Continue'));
      await wait(tester, 500);
      expect(title(page), findsOneWidget);
    }
  });
}
