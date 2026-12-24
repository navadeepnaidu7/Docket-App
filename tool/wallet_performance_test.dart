// Run with flutter test --no-pub tool/wallet_performance_test.dart -r expanded.
// Relative CPU and rebuild measurements, not device frame timings. Synthetic
// data only. Keep timing thresholds out of the regression suite.
import 'package:docket/features/cards/domain/card_scan_text.dart';
import 'package:docket/features/cards/domain/payment_card.dart';
import 'package:docket/features/cards/presentation/payment_card_stack_view.dart';
import 'package:docket/features/dashboard/domain/wallet_search.dart';
import 'package:docket/features/dashboard/presentation/widgets/dot_globe_painter.dart';
import 'package:docket/features/dashboard/presentation/widgets/wallet_backdrop.dart';
import 'package:docket/features/ids/application/id_media_service.dart';
import 'package:docket/features/ids/domain/id_scan_text.dart';
import 'package:docket/features/mrz_scanner/application/full_page_extractor.dart';
import 'package:docket/features/notifications/domain/notification_preferences.dart';
import 'package:docket/features/notifications/domain/reminder_planner.dart';
import 'package:docket/features/tickets/domain/flight_geo.dart';
import 'package:docket/features/tickets/domain/flight_pass_models.dart';
import 'package:docket/features/tickets/domain/pass_catalog.dart';
import 'package:docket/features/tickets/domain/pass_status.dart';
import 'package:docket/features/tickets/presentation/flight/flight_map_land.dart';
import 'package:docket/features/tickets/presentation/flight/flight_route_map.dart';
import 'package:docket/shared/widgets/stacked_card_deck.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:timezone/timezone.dart' as tz;

void _measure(String label, int expected, int Function() run) {
  for (var i = 0; i < 5; i++) {
    expect(run(), expected);
  }
  final times = <double>[];
  for (var i = 0; i < 11; i++) {
    var total = 0;
    var iterations = 0;
    final watch = Stopwatch()..start();
    do {
      total += run();
      iterations++;
    } while (watch.elapsedMicroseconds < 20000);
    watch.stop();
    expect(total, expected * iterations);
    times.add(watch.elapsedMicroseconds / iterations);
  }
  times.sort();
  debugPrintSynchronously('$label median ${times[5].toStringAsFixed(1)} us');
}

Future<void> _measureUpdates(
  WidgetTester tester,
  String label,
  void Function(int) update,
) async {
  const count = 30;
  int builds = 0;
  final previous = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    builds++;
    previous?.call(element, builtOnce);
  };
  try {
    for (var i = 1; i <= count; i++) {
      update(i);
      await tester.pump(const Duration(milliseconds: 16));
    }
  } finally {
    debugOnRebuildDirtyWidget = previous;
  }
  debugPrintSynchronously('$label / $count updates / $builds widget builds');
}

void main() {
  for (final count in [50, 500]) {
    test('wallet operations with $count distinct bookings', () {
      final passes = List.generate(
        count,
        (i) => MoviePassItem.fromJson({
          'id': 'booking-$i',
          'movieTitle': 'Movie $i',
          'cinemaName': 'City Cinema',
          'screen': 'Screen ${i % 5}',
          'showAt': DateTime.utc(2030, 1, 2, 18, i % 60).toIso8601String(),
          'bookingId': 'ABC-$i',
          'status': 'active',
        }),
      );
      final entries = passes.map(WalletSearchEntry.pass).toList();
      _measure('open search and read first 8 rows ($count)', count, () {
        final fresh = passes.map(WalletSearchEntry.pass).toList();
        final results = searchWallet(fresh, '', WalletSearchScope.all);
        for (final row in results.take(8)) {
          if (row.title.isEmpty || row.subtitle.isEmpty) return -1;
        }
        return results.length;
      });
      _measure('open search and type first key ($count)', count, () {
        final fresh = passes.map(WalletSearchEntry.pass).toList();
        return searchWallet(fresh, 'm', WalletSearchScope.all).length;
      });
      _measure(
        'empty search ($count)',
        count,
        () => searchWallet(entries, '', WalletSearchScope.all).length,
      );
      const queries = ['m', 'mo', 'mov', 'movie', 'movie c', 'movie city'];
      _measure('six edits ($count)', count * queries.length, () {
        var hits = 0;
        for (final q in queries) {
          hits += searchWallet(entries, q, WalletSearchScope.all).length;
        }
        return hits;
      });
      _measure(
        'formatted reference ($count)',
        1,
        () => searchWallet(
          entries,
          'abc${count - 1}',
          WalletSearchScope.all,
        ).length,
      );
      final now = DateTime.utc(2030, 1, 1);
      _measure(
        'reminder planning ($count)',
        count,
        () => planReminders(
          passes: passes,
          preferences: const NotificationPreferences(quietEnabled: false),
          firstSeen: const {},
          now: now,
          deviceZone: tz.UTC,
        ).length,
      );
    });
  }

  testWidgets('wallet motion', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final cards = List.generate(15, (i) => PaymentCard(id: 'card-$i'));
    final page = ValueNotifier(0.0);
    addTearDown(page.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: WalletBackdrop(items: cards, pageNotifier: page),
      ),
    );
    await _measureUpdates(tester, 'backdrop swipe', (i) => page.value = i / 30);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PaymentCardStackView(cards: cards, onOpen: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = tester
        .widget<SingleChildScrollView>(
          find.byKey(const Key('payment-card-stack-scroll')),
        )
        .controller!;
    await _measureUpdates(
      tester,
      '15-card scroll',
      (i) => scroll.jumpTo(i * 8),
    );
    expect(scroll.offset, 240);
    final deck = DeckController();
    addTearDown(deck.dispose);
    int faces = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StackedCardDeck(
          controller: deck,
          itemCount: 100,
          itemBuilder: (_, index) {
            faces++;
            return Text('Pass $index');
          },
        ),
      ),
    );
    faces = 0;
    deck.animateToIndex(1);
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(deck.index, 1);
    debugPrintSynchronously('one pass swipe / $faces face builder calls');

    // Dot globe rotation: 0 widget builds across 30 animation frames.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DotGlobeWidget(size: 200))),
    );
    await _measureUpdates(tester, 'dot globe rotation', (_) {});

    // Live flight route map pulse: 0 widget builds across 30 live pulse frames.
    final liveFlight = FlightPass(
      id: 'fl-live',
      airline: 'IndiGo',
      flightNumber: '6E 2134',
      origin: const FlightAirport(code: 'DEL', city: 'New Delhi'),
      destination: const FlightAirport(code: 'BLR', city: 'Bengaluru'),
      status: TicketStatus.active,
      departAt: AirportTime(
        DateTime.utc(2030, 1, 2, 12, 0),
        const Duration(hours: 5, minutes: 30),
      ),
      live: const FlightLive(
        state: FlightLiveState.enRoute,
        position: GeoPoint(21.0, 77.5),
        altitudeFt: 36000,
        groundSpeedKt: 452,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 361,
            child: FlightRouteMap(
              pass: liveFlight,
              now: DateTime.utc(2030, 1, 2, 12, 30),
            ),
          ),
        ),
      ),
    );
    await _measureUpdates(tester, 'flight map live pulse', (_) {});
  });

  test('flight shading, OCR parsing and identity rectify benchmarks', () {
    final duskUtc = DateTime.utc(2030, 1, 2, 12, 30);
    // Naive baseline equivalent of the pre-optimization solarElevation loop.
    int naiveShading(int stride) {
      var count = 0;
      const r = FlightMapLand.runs;
      const s = FlightMapLand.pitch;
      for (int k = 0; k + 2 < r.length; k += 3) {
        final row = r[k];
        if (row % stride != 0) continue;
        final dy = s / 2 + row * s;
        final lat = FlightMapLand.north - dy / FlightMapLand.yPerDegree;
        for (int col = r[k + 1]; col <= r[k + 2]; col++) {
          if (col % stride != 0) continue;
          final dx = s / 2 + col * s;
          final lon = FlightMapLand.west + dx / FlightMapLand.xPerDegree;
          final e = solarElevation(GeoPoint(lat, lon), duskUtc);
          if (e > -90) count++;
        }
      }
      return count;
    }

    for (final stride in [3, 1]) {
      final expected = FlightRouteMap.computeShadingBucketCountForTest(
        duskUtc,
        stride,
      );
      _measure(
        'flight solar shading naive (stride=$stride)',
        expected,
        () => naiveShading(stride),
      );
      _measure(
        'flight solar shading optimized (stride=$stride)',
        expected,
        () => FlightRouteMap.computeShadingBucketCountForTest(duskUtc, stride),
      );
    }

    const sampleAadhaar =
        'Government of India\nAsha Rao\nDOB: 14/08/1996\nFEMALE\n2345 6789 0125\nAddress: 42 MG Road, Bengaluru 560001';
    const samplePan =
        'INCOME TAX DEPARTMENT\nGOVT. OF INDIA\nName\nASHA RAO\nFather Name\nMOHAN RAO\n14/08/1996\nABCPD1234F';
    const sampleCard =
        'HDFC BANK\n4532 0151 1283 0366\nVALID THRU 08/29\nASHA RAO\nCVV 482';
    const samplePassport =
        'Surname: RAO\nGiven Names: ASHA\nCountry of Issue: INDIA\nDate of Issue: 12/05/2021\nPlace of Birth: BENGALURU';
    final now = DateTime(2026, 6, 1);
    _measure('live OCR parse bundle (4 docs)', 4, () {
      var ok = 0;
      if (parseAadhaarText(sampleAadhaar, now: now).holderName.isNotEmpty) ok++;
      if (parsePanText(samplePan, now: now).documentNumber.isNotEmpty) ok++;
      if (parseCardOcr(sampleCard, now: now).number.isNotEmpty) ok++;
      if (FullPageExtractor.extract(samplePassport).fullName.isNotEmpty) ok++;
      return ok;
    });

    final dummyPng = Uint8List(4096);
    const identityCorners = <Offset>[
      Offset.zero,
      Offset(1, 0),
      Offset(1, 1),
      Offset(0, 1),
    ];
    _measure(
      'rectifyIdImage identity fast-path',
      4096,
      () => rectifyIdImage((dummyPng, identityCorners)).length,
    );
  });
}
