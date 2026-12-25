// Quantifiable benchmark for display theme switching and card scrolling.
// Run with: flutter test --no-pub tool/theme_and_scroll_benchmark_test.dart -r expanded
import 'dart:async';
import 'package:docket/app.dart';
import 'package:docket/core/theme/theme_provider.dart';
import 'package:docket/features/cards/domain/payment_card.dart';
import 'package:docket/features/cards/presentation/payment_card_stack_view.dart';
import 'package:docket/features/dashboard/presentation/widgets/dot_indicator.dart';
import 'package:docket/features/tickets/domain/pass_catalog.dart';
import 'package:docket/features/tickets/domain/pass_history_category.dart';
import 'package:docket/features/tickets/presentation/history/archive_pass_deck.dart';
import 'package:docket/shared/widgets/rolling_card_page.dart';
import 'package:docket/shared/widgets/stacked_card_deck.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LayerCounts {
  int opacity = 0;
  int colorFilter = 0;
  int transform = 0;
  int total = 0;
}

_LayerCounts _countLayers(WidgetTester tester) {
  final counts = _LayerCounts();
  void walk(Layer? layer) {
    if (layer == null) return;
    counts.total++;
    if (layer is OpacityLayer) counts.opacity++;
    if (layer is ColorFilterLayer) counts.colorFilter++;
    if (layer is TransformLayer) counts.transform++;
    if (layer is ContainerLayer) {
      Layer? child = layer.firstChild;
      while (child != null) {
        walk(child);
        child = child.nextSibling;
      }
    }
  }

  // ignore: invalid_use_of_protected_member
  walk(tester.binding.renderViews.first.debugLayer);
  return counts;
}

Future<({int builds, int peakSaveLayers, int maxTransformLayers})>
_measureScrollFrames(
  WidgetTester tester, {
  required int frames,
  required FutureOr<void> Function(int frame) step,
  Duration stepDuration = const Duration(milliseconds: 16),
}) async {
  int builds = 0;
  int peakSaveLayers = 0;
  int maxTransformLayers = 0;
  final previous = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    builds++;
    previous?.call(element, builtOnce);
  };
  try {
    for (int i = 1; i <= frames; i++) {
      await step(i);
      await tester.pump(stepDuration);
      final layers = _countLayers(tester);
      final saveLayers = layers.opacity + layers.colorFilter;
      if (saveLayers > peakSaveLayers) peakSaveLayers = saveLayers;
      if (layers.transform > maxTransformLayers) {
        maxTransformLayers = layers.transform;
      }
    }
  } finally {
    debugOnRebuildDirtyWidget = previous;
  }
  return (
    builds: builds,
    peakSaveLayers: peakSaveLayers,
    maxTransformLayers: maxTransformLayers,
  );
}

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('1. Display theme switch (Light -> Dark over 40 frames)', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    int controllerEmits = 0;
    container.listen<ThemeControllerState>(themeControllerProvider, (_, _) {
      controllerEmits++;
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const DocketApp(hasSeenOnboarding: false),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    controllerEmits = 0;

    // Trigger Light -> Dark switch and step through full 620ms animation (40 x 16ms).
    int builds = 0;
    int materialAppBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      builds++;
      if (element.widget is MaterialApp) materialAppBuilds++;
      previous?.call(element, builtOnce);
    };
    try {
      await container
          .read(themeControllerProvider.notifier)
          .setPreference(AppThemePreference.dark);
      for (int i = 0; i < 42; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }

    // Also test a no-op setPreference(dark) to verify duplicate-emission elimination.
    final emitsBeforeNoOp = controllerEmits;
    await container
        .read(themeControllerProvider.notifier)
        .setPreference(AppThemePreference.dark);
    final noOpEmits = controllerEmits - emitsBeforeNoOp;

    debugPrintSynchronously(
      'BENCH theme_switch | builds=$builds | materialAppBuilds=$materialAppBuilds '
      '| controllerEmits=$controllerEmits | noOpEmits=$noOpEmits',
    );
  });

  testWidgets('2. Vertical card scroll (RollingCardPage + DotIndicator, 30 frames)', (
    tester,
  ) async {
    final ctrl = PageController();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              PageView.builder(
                controller: ctrl,
                scrollDirection: Axis.vertical,
                itemCount: 10,
                itemBuilder: (context, index) => RollingCardPage(
                  controller: ctrl,
                  index: index,
                  padding: const EdgeInsets.fromLTRB(20, 8, 28, 80),
                  child: Container(
                    height: 420,
                    decoration: BoxDecoration(
                      color: Colors.indigo,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Center(child: Text('Card $index')),
                  ),
                ),
              ),
              Positioned(
                right: 12,
                top: 0,
                bottom: 80,
                child: Center(
                  child: DotIndicator.animated(
                    count: 5,
                    listenable: ctrl,
                    pageOf: () => ctrl.hasClients ? (ctrl.page ?? 0) : 0,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final viewportHeight = tester.getSize(find.byType(PageView)).height;
    final res = await _measureScrollFrames(
      tester,
      frames: 30,
      step: (i) => ctrl.jumpTo(viewportHeight * (i / 30.0)),
    );
    debugPrintSynchronously(
      'BENCH vertical_card_scroll | builds=${res.builds} '
      '| peakSaveLayers=${res.peakSaveLayers} | maxTransforms=${res.maxTransformLayers}',
    );
  });

  testWidgets('3. Horizontal Pass Deck swipe (StackedCardDeck, 30 frames)', (
    tester,
  ) async {
    final deck = DeckController();
    addTearDown(deck.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StackedCardDeck(
            controller: deck,
            itemCount: 30,
            itemBuilder: (_, i) => Container(
              height: 460,
              decoration: BoxDecoration(
                color: Colors.teal,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Center(child: Text('Pass $i')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    deck.animateToIndex(2);
    final res = await _measureScrollFrames(
      tester,
      frames: 30,
      step: (_) {},
    );
    debugPrintSynchronously(
      'BENCH stacked_deck_swipe | builds=${res.builds} '
      '| peakSaveLayers=${res.peakSaveLayers} | maxTransforms=${res.maxTransformLayers}',
    );
  });

  testWidgets('4. Archive Pass Deck scrub (ArchivePassDeck, 30 frames)', (
    tester,
  ) async {
    final items = List.generate(
      30,
      (i) => MoviePassItem.fromJson({
        'id': 'arch-$i',
        'movieTitle': 'Film $i',
        'showAt': '2030-05-${(i % 28 + 1).toString().padLeft(2, '0')}',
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
    await tester.pumpAndSettle();

    // Measure settled hero saveLayers too!
    final settledLayers = _countLayers(tester);

    final dial = tester.getRect(find.byKey(ArchivePassDeck.dialKey));
    final gesture = await tester.startGesture(dial.centerLeft + const Offset(8, 0));
    final res = await _measureScrollFrames(
      tester,
      frames: 30,
      step: (i) async {
        final dx = (dial.width - 16) * (i / 30.0);
        await gesture.moveTo(dial.centerLeft + Offset(8 + dx, 0));
      },
    );
    await gesture.up();
    await tester.pumpAndSettle();

    debugPrintSynchronously(
      'BENCH archive_deck_scrub | builds=${res.builds} '
      '| settledSaveLayers=${settledLayers.opacity + settledLayers.colorFilter} '
      '(op=${settledLayers.opacity}, cf=${settledLayers.colorFilter}) '
      '| peakSaveLayers=${res.peakSaveLayers} | maxTransforms=${res.maxTransformLayers}',
    );
  });

  testWidgets('5. Selected PaymentCardStackView scroll (15 cards, 30 frames)', (
    tester,
  ) async {
    final cards = List.generate(15, (i) => PaymentCard(id: 'c$i'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: PaymentCardStackView(cards: cards, onOpen: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Select card 3 so it pins at the top while the stack scrolls underneath.
    final face3 = find.byKey(const ValueKey('stack-face-c3'));
    await tester.tapAt(tester.getTopLeft(face3) + const Offset(60, 24));
    await tester.pumpAndSettle();

    final scroll = tester
        .widget<SingleChildScrollView>(
          find.byKey(const Key('payment-card-stack-scroll')),
        )
        .controller!;

    final res = await _measureScrollFrames(
      tester,
      frames: 30,
      step: (i) => scroll.jumpTo(i * 10.0),
    );
    debugPrintSynchronously(
      'BENCH selected_card_stack_scroll | builds=${res.builds} '
      '| peakSaveLayers=${res.peakSaveLayers} | maxTransforms=${res.maxTransformLayers}',
    );
  });
}
