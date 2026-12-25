import 'package:docket/core/motion/drift_clock.dart';
import 'package:docket/features/cards/domain/card_surface.dart';
import 'package:docket/features/cards/presentation/card_material.dart';
import 'package:docket/features/cards/presentation/living_card_material.dart';
import 'package:docket/features/dashboard/presentation/widgets/membership_horizon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

/// Frames drawn over one second of a 120Hz display.
Future<int> _framesPerSecond(WidgetTester tester) async {
  int frames = 0;
  bool counting = true;
  void count(Duration _) {
    if (!counting) return;
    frames++;
    // Runs after the next frame, without asking for one.
    SchedulerBinding.instance.addPostFrameCallback(count);
  }

  SchedulerBinding.instance.addPostFrameCallback(count);
  for (int i = 0; i < 120; i++) {
    await tester.pump(const Duration(microseconds: 1000000 ~/ 120));
  }
  counting = false;
  return frames;
}

Widget _card({bool active = true, Key? key}) => SizedBox(
  key: key,
  width: 320,
  height: 200,
  child: LivingCardMaterial(
    surface: cardSurfaceStyle('hdfc', 0),
    active: active,
    child: const SizedBox.expand(),
  ),
);

void main() {
  testWidgets('clocks share one beat and hold their place while stopped', (
    WidgetTester tester,
  ) async {
    final DriftClock a = DriftClock()..start();
    final DriftClock b = DriftClock();
    await tester.pump(const Duration(milliseconds: 30));
    b.start();
    // The beat that was already running moves both at once.
    await tester.pump(const Duration(milliseconds: 20));
    expect((a.seconds, b.seconds), (0.05, 0.05));

    a.stop();
    await tester.pump(const Duration(seconds: 1));
    expect(a.seconds, 0.05);
    expect(b.seconds, closeTo(1.05, 1e-9));
    expect(b.loop(const Duration(seconds: 1)), closeTo(0.05, 1e-9));

    a.start();
    await tester.pump(const Duration(milliseconds: 50));
    expect(a.seconds, 0.1);
    b.reset();
    expect(b.seconds, 0);
    expect(b.isRunning, isFalse);
    a.dispose();
    b.dispose();
  });

  testWidgets('a listener may dispose another running clock', (
    WidgetTester tester,
  ) async {
    final DriftClock a = DriftClock();
    final DriftClock b = DriftClock()..start();
    a
      ..addListener(b.dispose)
      ..start();
    // Put `a` first in the beat.
    b.stop();
    b.start();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    a.dispose();
  });

  testWidgets('idle ambient surfaces settle at the drift rate, together', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: <Widget>[
            const Positioned.fill(child: MembershipHorizon()),
            _card(),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));

    expect(await _framesPerSecond(tester), inInclusiveRange(18, 21));
  });

  testWidgets('touch still moves the card on every frame', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: Center(child: _card())));
    await tester.pump(const Duration(seconds: 3));
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(LivingCardMaterial)) + const Offset(80, 40),
    );
    await tester.pump(const Duration(milliseconds: 8));
    for (int i = 0; i < 10; i++) {
      expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('drift pauses with tickers, the app and reduced motion', (
    WidgetTester tester,
  ) async {
    Widget horizon({bool tickers = true, bool reduced = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: TickerMode(enabled: tickers, child: const MembershipHorizon()),
      ),
    );
    await tester.pumpWidget(horizon());
    await tester.pump(const Duration(seconds: 3));
    expect(await _framesPerSecond(tester), greaterThan(15));

    await tester.pumpWidget(horizon(tickers: false));
    await tester.pump(const Duration(milliseconds: 50));
    expect(await _framesPerSecond(tester), 0);

    await tester.pumpWidget(horizon());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 50));
    expect(await _framesPerSecond(tester), 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(await _framesPerSecond(tester), greaterThan(15));

    await tester.pumpWidget(horizon(reduced: true));
    await tester.pump(const Duration(milliseconds: 50));
    expect(await _framesPerSecond(tester), 0);
  });

  testWidgets('a card that is not in front holds its light still', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: Center(child: _card(active: false))),
    );
    await tester.pump(const Duration(seconds: 1));
    final CardMaterial painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((CustomPaint paint) => paint.painter)
        .whereType<CardMaterial>()
        .single;
    expect(painter.time!.isRunning, isFalse);
    expect(await _framesPerSecond(tester), 0);
  });
}
