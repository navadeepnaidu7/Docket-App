import 'dart:async';

import 'package:docket/features/onboarding/presentation/graphite/graphite_onboarding.dart';
import 'package:docket/features/onboarding/presentation/graphite/graphite_pages.dart';
import 'package:docket/shared/widgets/bounce_tap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  int signIns = 0;
  int entries = 0;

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
    Future<bool> Function()? signIn,
  }) async {
    signIns = 0;
    entries = 0;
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
              onSignIn: () async {
                signIns++;
                return signIn == null ? true : await signIn();
              },
              onEnter: () => entries++,
            ),
          ),
        ),
      ),
    );
    await wait(tester, 1600);
  }

  const String guest = 'Continue without an account';
  const String google = 'Continue with Google';
  const String enter = 'Enter Docket';

  Future<void> advance(WidgetTester tester, int page) async {
    final String action = switch (graphitePages[page - 1].scene) {
      GraphiteScene.welcome => 'Get Started',
      GraphiteScene.account => guest,
      _ => 'Continue',
    };
    await tester.tap(find.text(action));
  }

  Future<void> skipFeatures(WidgetTester tester) async {
    await tester.tap(find.text('Get Started'));
    await wait(tester, 1200);
    await tester.tap(find.text('Skip'));
    await wait(tester, 1800);
  }

  Finder title(int page) => find.text(graphitePages[page].title);

  Finder action(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(BounceTap));

  testWidgets(
    'Get Started narrows to the right before Skip appears on the left',
    (WidgetTester tester) async {
      await open(tester);
      final Rect start = tester.getRect(action('Get Started'));
      expect(find.text('Skip'), findsNothing);
      expect(start.width, greaterThan(168));
      expect(start.center.dx, 195);
      expect(find.bySemanticsLabel('Skip'), findsNothing);

      await tester.tap(action('Get Started'));
      await wait(tester, 200);
      final Rect moving = tester.getRect(action('Continue'));
      expect(find.text('Skip'), findsNothing);
      await wait(tester, 1000);

      final Rect next = tester.getRect(action('Continue'));
      final Rect left = tester.getRect(action('Skip'));
      expect(next.width, lessThan(168));
      expect(left.right, lessThan(next.left));
      expect(left.center.dy, next.center.dy);
      expect(left.height, greaterThanOrEqualTo(48));
      expect(moving.width, inExclusiveRange(next.width, start.width));
      expect(
        moving.center.dx,
        inExclusiveRange(start.center.dx, next.center.dx),
      );
      expect(next.center.dy, start.center.dy);

      await tester.binding.handlePopRoute();
      await wait(tester, 1200);
      expect(tester.getRect(action('Get Started')), start);
      expect(find.text('Skip'), findsNothing);
    },
  );

  testWidgets('Guest visits every page and enters only from the celebration', (
    WidgetTester tester,
  ) async {
    await open(tester);
    expect(title(0), findsOneWidget);
    for (int page = 1; page < graphitePages.length; page++) {
      await advance(tester, page);
      await wait(tester, 1200);
      expect(title(page), findsOneWidget);
      expect(title(page - 1), findsNothing);
      expect(
        find.text('Skip').hitTestable(),
        page >= graphitePages.length - 2 ? findsNothing : findsOneWidget,
      );
      if (graphitePages[page].scene == GraphiteScene.order) {
        // Let the passes cycle back to the first brand, then leave mid-turn.
        await tester.pump(const Duration(seconds: 13));
        await wait(tester, 1250);
        expect(title(page), findsOneWidget);
        expect(find.text('Continue').hitTestable(), findsOneWidget);
      }
    }
    expect((signIns, entries), (0, 0));
    expect(find.text(google), findsNothing);
    await wait(tester, 3300);
    await tester.tap(find.text(enter));
    expect((signIns, entries), (0, 1));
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

  testWidgets('Account choice cannot be swiped past and guest can go back', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await skipFeatures(tester);
    expect(find.text('Create an account'), findsOneWidget);
    expect(find.text('Contact support').hitTestable(), findsOneWidget);
    expect(find.text('Terms of Service').hitTestable(), findsOneWidget);
    expect(find.text('Skip'), findsNothing);
    await tester.fling(title(5), const Offset(-250, 0), 1600);
    await wait(tester, 1500);
    expect(find.text(enter), findsNothing);
    await tester.tap(find.text(guest));
    await wait(tester, 4500);
    expect(find.text(enter).hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await wait(tester, 1500);
    expect(find.text(google).hitTestable(), findsOneWidget);
    expect((signIns, entries), (0, 0));
  });

  testWidgets(
    'Google cancellation stays on account and success waits for Enter',
    (WidgetTester tester) async {
      final Completer<bool> result = Completer<bool>();
      await open(
        tester,
        signIn: () async => signIns == 1 ? result.future : true,
      );
      await skipFeatures(tester);
      await tester.tap(find.text(google));
      await tester.pump();
      await tester.tap(find.text(guest));
      await tester.binding.handlePopRoute();
      await wait(tester, 600);
      expect(title(5), findsOneWidget);
      expect((signIns, entries), (1, 0));
      result.complete(false);
      await wait(tester, 600);
      expect(find.text(google).hitTestable(), findsOneWidget);
      await tester.tap(find.text(google));
      await wait(tester, 4500);
      expect(title(6), findsOneWidget);
      expect(find.text(guest), findsNothing);
      expect((signIns, entries), (2, 0));
      await tester.tap(find.text(enter));
      expect(entries, 1);
    },
  );

  testWidgets(
    'Completion waits for the check, then reveals heading before entry',
    (WidgetTester tester) async {
      await open(tester);
      await skipFeatures(tester);
      await tester.tap(find.text(guest));
      await wait(tester, 3400);
      final Finder heading = find.bySemanticsLabel(graphitePages.last.title);
      expect(heading, findsNothing);
      expect(find.text(enter), findsNothing);
      expect(find.bySemanticsLabel(enter), findsNothing);
      await wait(tester, 350);
      expect(heading, findsOneWidget);
      expect(find.text(enter).hitTestable(), findsNothing);
      expect(find.bySemanticsLabel(enter), findsNothing);
      await wait(tester, 750);
      expect(find.bySemanticsLabel(enter), findsOneWidget);
      expect(find.text(enter).hitTestable(), findsOneWidget);
      expect(entries, 0);
    },
  );

  testWidgets('Large sign-in text fits on a narrow screen', (
    WidgetTester tester,
  ) async {
    await open(tester, size: const Size(320, 568), text: 1.35);
    await tester.tap(action('Get Started'));
    await wait(tester, 1200);
    await tester.tap(action('Skip'));
    await wait(tester, 1200);
    const String label = google;
    final Rect pill = tester.getRect(action(label));
    final Rect words = tester.getRect(find.text(label));
    expect(words.right, lessThan(pill.right));
    expect(words.left, greaterThan(pill.left));
  });

  testWidgets('Swiping turns pages and a short drag springs back', (
    WidgetTester tester,
  ) async {
    await open(tester);
    final Rect start = tester.getRect(action('Get Started'));
    final TestGesture swipe = await tester.startGesture(
      tester.getCenter(title(0)),
    );
    await swipe.moveBy(const Offset(-24, 0));
    await swipe.moveBy(const Offset(-60, 0));
    await tester.pump();
    final Rect held = tester.getRect(action('Get Started'));
    expect(held.center.dx, greaterThan(start.center.dx));
    await wait(tester, 350);
    expect(tester.getRect(action('Get Started')), held);
    await swipe.up();
    await wait(tester, 1200);
    expect(title(0), findsOneWidget);
    expect(tester.getRect(action('Get Started')), start);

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
        await advance(tester, page);
        await wait(tester, 1200);
        expect(tester.takeException(), isNull);
      }
      await wait(tester, 3300);
      expect(find.text(enter).hitTestable(), findsOneWidget);
      final Rect heading = tester.getRect(title(graphitePages.length - 1));
      final Rect button = tester.getRect(action(enter));
      expect(heading.center.dx, closeTo(size.width / 2, 0.5));
      expect(button.center.dx, closeTo(heading.center.dx, 0.5));
      expect(button.top - heading.bottom, inInclusiveRange(24, 40));
      expect(button.bottom, lessThanOrEqualTo(size.height - 24));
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
      await advance(tester, page);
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
      await advance(tester, page);
      await wait(tester, 500);
      expect(title(page), findsOneWidget);
    }
    expect(find.text(enter).hitTestable(), findsOneWidget);
  });
}
