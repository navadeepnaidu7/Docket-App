import 'package:docket/core/wallet/wallet_backdrop_tilt.dart';
import 'package:docket/features/cards/domain/payment_card.dart';
import 'package:docket/features/cards/presentation/payment_card_stack_view.dart';
import 'package:docket/features/dashboard/presentation/widgets/wallet_backdrop.dart';
import 'package:docket/features/tickets/domain/pass_catalog.dart';
import 'package:docket/features/tickets/domain/pass_history_category.dart';
import 'package:docket/features/tickets/presentation/history/archive_pass_deck.dart';
import 'package:docket/shared/widgets/stacked_card_deck.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets(
    'a scrolled stack pins the selected card and clips the deck below it',
    (tester) async {
      final cards = List.generate(15, (i) => PaymentCard(id: 'c$i'));
      PaymentCard? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: PaymentCardStackView(
                cards: cards,
                onOpen: (c) => opened = c,
              ),
            ),
          ),
        ),
      );
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('payment-card-stack-scroll')),
          )
          .controller!;
      Finder face(int i) => find.byKey(ValueKey('stack-face-c$i'));
      scroll.jumpTo(176);
      await tester.pump();
      await tester.tapAt(tester.getTopLeft(face(3)) + const Offset(60, 24));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(face(3)).dy, 0);
      final underneath = tester.getTopLeft(face(4));
      scroll.jumpTo(240);
      await tester.pump();
      expect(tester.getTopLeft(face(3)).dy, 0);
      expect(tester.getTopLeft(face(4)).dy, underneath.dy - 64);
      await tester.tapAt(tester.getTopLeft(face(3)) + const Offset(60, 100));
      expect(opened, same(cards[3]));
      await tester.tap(find.byKey(const Key('return-to-card-stack')));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(face(3)).dy, closeTo(24, .01));
    },
  );

  testWidgets(
    'pass motion reuses faces and still accepts new data and actions',
    (tester) async {
      final controller = DeckController();
      addTearDown(controller.dispose);
      var builds = 0;
      String? opened;
      Widget deck(String revision) => MaterialApp(
        home: StackedCardDeck(
          controller: controller,
          itemCount: 100,
          itemBuilder: (_, i) {
            builds++;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => opened = '$revision-$i',
              child: SizedBox(height: 200, child: Text('$revision-$i')),
            );
          },
        ),
      );
      await tester.pumpWidget(deck('old'));
      expect(builds, 4);
      // Tap the strip between the right edges of the first two cards.
      await tester.tapAt(const Offset(756, 300));
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(controller.index, 1);
      expect(opened, isNull);
      expect(builds, 5);
      await tester.pumpWidget(deck('new'));
      expect(find.text('old-1'), findsNothing);
      expect(find.text('new-1'), findsOneWidget);
      await tester.tapAt(const Offset(400, 300));
      expect(opened, 'new-1');
    },
  );

  testWidgets('archive scrub replaces the visible window, date and ordinal', (
    tester,
  ) async {
    final items = List.generate(
      100,
      (i) => MoviePassItem.fromJson({
        'id': 'p$i',
        'movieTitle': 'Film $i',
        'showAt': i < 50 ? '2030-05-12' : '2029-01-12',
        'status': 'expired',
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchivePassDeck(
            category: PassHistoryCategory.movie,
            items: items,
            onRemove: (_) {},
          ),
        ),
      ),
    );
    expect(find.byKey(ArchivePassDeck.cardKey('p0')), findsOneWidget);
    expect(find.byKey(ArchivePassDeck.cardKey('p4')), findsNothing);
    expect(find.text('MAY'), findsOneWidget);
    final dial = tester.getRect(find.byKey(ArchivePassDeck.dialKey));
    await tester.tapAt(dial.centerRight - const Offset(1, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(ArchivePassDeck.cardKey('p0')), findsNothing);
    expect(find.byKey(ArchivePassDeck.cardKey('p99')), findsOneWidget);
    expect(find.text('JAN'), findsOneWidget);
    expect(find.text('100 / 100'), findsOneWidget);
  });

  testWidgets('backdrop repaints directly and detaches on disposal', (
    tester,
  ) async {
    final page = ValueNotifier(0.0);
    final tilt = WalletBackdropTilt();
    addTearDown(page.dispose);
    addTearDown(tilt.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: WalletBackdrop(
          items: [
            PaymentCard(id: 'a'),
            PaymentCard(id: 'b'),
          ],
          pageNotifier: page,
          tiltNotifier: tilt,
        ),
      ),
    );
    final paint = find.descendant(
      of: find.byType(WalletBackdrop),
      matching: find.byType(CustomPaint),
    );
    final painter = tester.widget<CustomPaint>(paint).painter!;
    var updates = 0;
    void onPaint() => updates++;
    painter.addListener(onPaint);
    page.value = 0.5;
    tilt.update(tiltX: .1, tiltY: .2, isDragging: true);
    await tester.pump();
    expect(updates, 2);
    expect(tester.widget<CustomPaint>(paint).painter, same(painter));
    await tester.pump(const Duration(milliseconds: 540));
    expect(updates, greaterThan(2));
    final beforePause = updates;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    try {
      await tester.pump(const Duration(seconds: 1));
      expect(updates, beforePause);
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pump(const Duration(milliseconds: 60));
    expect(updates, greaterThan(beforePause));
    painter.removeListener(onPaint);
    await tester.pumpWidget(const SizedBox.shrink());
    page.value = 1;
    tilt.reset();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
