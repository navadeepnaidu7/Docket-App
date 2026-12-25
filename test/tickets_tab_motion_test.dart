import 'package:docket/core/dev/dev_flags.dart';
import 'package:docket/core/dev/dev_flags_provider.dart';
import 'package:docket/features/dashboard/presentation/widgets/ids_tab.dart';
import 'package:docket/features/tickets/application/pass_ingest_controller.dart';
import 'package:docket/features/tickets/application/pass_ingest_service.dart';
import 'package:docket/features/tickets/application/pass_list_provider.dart';
import 'package:docket/features/tickets/domain/pass_catalog.dart';
import 'package:docket/features/tickets/domain/ticket_models.dart';
import 'package:docket/features/tickets/presentation/pass_card.dart';
import 'package:docket/features/tickets/presentation/ticket_detail_screen.dart';
import 'package:docket/features/tickets/presentation/tickets_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const PnrPassIngestRequest _request = PnrPassIngestRequest('1234567890');

class _Ingest extends PassIngestController {
  @override
  PassIngestUiState build() => const PassIngestIdle();

  void enter(PassIngestPhase phase) =>
      state = PassIngestRunning(request: _request, phase: phase);
}

/// Every widget rebuilt while [action] runs.
Future<Set<Type>> _rebuilt(Future<void> Function() action) async {
  final Set<Type> types = <Type>{};
  debugOnRebuildDirtyWidget = (Element element, bool _) =>
      types.add(element.widget.runtimeType);
  try {
    await action();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return types;
}

TrainPass _train({TicketStatus status = TicketStatus.active}) => TrainPass(
  id: 't',
  operator: 'IRCTC',
  trainNumber: '12932',
  trainName: 'Rajdhani Express',
  fromCode: 'HYB',
  fromName: 'Hyderabad',
  toCode: 'BLR',
  toName: 'Bengaluru',
  departTime: '07:10',
  arriveTime: '14:40',
  date: '16 Aug 2026',
  arrivalDate: '16 Aug 2026',
  duration: '7h 30m',
  ticketClass: 'AC 2 Tier',
  passengers: const <TicketPassenger>[
    TicketPassenger(name: 'N', coach: 'B2', seat: '32', berth: 'Lower'),
  ],
  pnr: '1234567890',
  bookingId: 'B',
  status: status,
  halts: const <TicketHalt>[
    TicketHalt(
      time: '07:10',
      station: 'Hyderabad',
      dateLabel: '',
      state: HaltState.departed,
    ),
    TicketHalt(
      time: '11:00',
      station: 'Guntakal',
      dateLabel: '',
      state: HaltState.arriving,
    ),
    TicketHalt(
      time: '14:40',
      station: 'Bengaluru',
      dateLabel: '',
      state: HaltState.upcoming,
    ),
  ],
);

Widget _host(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: child,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ProviderContainer> pumpTab(
    WidgetTester tester, {
    required List<WalletPassItem> passes,
    bool isActive = true,
  }) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        passIngestControllerProvider.overrideWith(_Ingest.new),
        activePassesProvider.overrideWith((Ref ref) => AsyncData(passes)),
        devFlagsProvider.overrideWith(
          (Ref ref) => DevFlagsNotifier.fixed(
            const DevFlags(useMockPasses: true, apiBaseUrl: ''),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: TicketsTab(isActive: isActive)),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  testWidgets('import progress never rebuilds the passes under it', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = await pumpTab(
      tester,
      passes: <WalletPassItem>[TrainPassItem(_train())],
    );
    expect(find.byType(WalletPassCard), findsOneWidget);
    final _Ingest ingest =
        container.read(passIngestControllerProvider.notifier) as _Ingest;

    final Set<Type> rebuilt = await _rebuilt(() async {
      for (final PassIngestPhase phase in PassIngestPhase.values) {
        ingest.enter(phase);
        await tester.pump(const Duration(milliseconds: 16));
      }
    });

    expect(rebuilt, isNotEmpty);
    expect(rebuilt, isNot(contains(TicketsTab)));
    expect(rebuilt, isNot(contains(WalletPassCard)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the empty tab shimmers only while it is showing', (
    WidgetTester tester,
  ) async {
    await pumpTab(tester, passes: const <WalletPassItem>[]);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await pumpTab(tester, passes: const <WalletPassItem>[], isActive: false);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final (String name, Widget preview) in const <(String, Widget)>[
    ('passes', EmptyPassesPreview()),
    ('docs', EmptyDocsPreview()),
  ]) {
    testWidgets('$name ghost cards sweep without rebuilding', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(Center(child: preview)));
      await tester.pump(); // The route settles its focus on the first frame.
      final Set<Type> rebuilt = await _rebuilt(
        () => tester.pump(const Duration(milliseconds: 300)),
      );
      expect(rebuilt, isEmpty);
      expect(tester.binding.hasScheduledFrame, isTrue);

      await tester.pumpWidget(_host(Center(child: preview), still: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  group('train timeline pulse', () {
    Future<void> openLive(
      WidgetTester tester,
      TrainPass ticket, {
      bool still = false,
    }) async {
      // Tall enough that the lazy list builds the tabs and their content.
      await tester.binding.setSurfaceSize(const Size(400, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: _host(TicketDetailScreen(ticket: ticket), still: still),
        ),
      );
      await tester.tap(find.text('Live status'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Guntakal'), findsOneWidget);
    }

    testWidgets('repaints the current stop without rebuilding any row', (
      WidgetTester tester,
    ) async {
      await openLive(tester, _train());
      final Set<Type> rebuilt = await _rebuilt(
        () => tester.pump(const Duration(milliseconds: 300)),
      );
      expect(rebuilt, isEmpty);
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets('rests once the journey is complete', (
      WidgetTester tester,
    ) async {
      await openLive(tester, _train(status: TicketStatus.expired));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('rests under reduced motion', (WidgetTester tester) async {
      await openLive(tester, _train(), still: true);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
