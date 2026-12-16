import 'package:docket/features/scan_preview/scan_preview_documents.dart';
import 'package:docket/features/tickets/application/pass_ingest_controller.dart';
import 'package:docket/features/tickets/application/pass_ingest_service.dart';
import 'package:docket/features/tickets/domain/pass_ingest.dart';
import 'package:docket/features/tickets/presentation/add/pass_ingest_morph_overlay.dart';
import 'package:docket/shared/widgets/scan_morph/scan_morph_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildHarness({
    required ScanMorphController controller,
    bool disableAnimations = false,
    bool waitForExternalReady = false,
    VoidCallback? onSettled,
    VoidCallback? onPrimaryTap,
  }) {
    final spec = ScanScenarioSpec.of(ScanPreviewScenario.panId);
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(
          body: ScanMorphStage(
            controller: controller,
            documentAspectRatio: spec.documentAspectRatio,
            documentWidthFactor: spec.documentWidthFactor,
            documentCornerRadius: spec.documentCornerRadius,
            highlightBoxes: spec.highlightBoxes,
            sourceDocument: buildPreviewSourceDocument(
              ScanPreviewScenario.panId,
            ),
            scanDuration: const Duration(milliseconds: 300),
            morphDuration: const Duration(milliseconds: 240),
            waitForExternalReady: waitForExternalReady,
            onSettled: onSettled,
            destinationBuilder: (BuildContext context, double settleProgress) {
              return buildPreviewDestination(
                context: context,
                scenario: ScanPreviewScenario.panId,
                brightness: Brightness.dark,
                settleProgress: settleProgress,
                onRetake: () => controller.resetToViewfinder(),
                onPrimaryAction: onPrimaryTap ?? () {},
              );
            },
          ),
        ),
      ),
    );
  }

  testWidgets('reduced motion settles immediately and exposes CTA', (
    WidgetTester tester,
  ) async {
    final controller = ScanMorphController();
    addTearDown(controller.dispose);
    bool settled = false;
    bool tapped = false;

    await tester.pumpWidget(
      buildHarness(
        controller: controller,
        disableAnimations: true,
        onSettled: () => settled = true,
        onPrimaryTap: () => tapped = true,
      ),
    );
    expect(controller.phase, ScanMorphPhase.viewfinder);

    controller.triggerCapture();
    await tester.pump();
    expect(controller.phase, ScanMorphPhase.settled);
    expect(settled, isTrue);

    await tester.tap(find.text('Save PAN card'));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('async server wait loops in scanning until marked ready', (
    WidgetTester tester,
  ) async {
    final controller = ScanMorphController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      buildHarness(
        controller: controller,
        waitForExternalReady: true,
      ),
    );

    controller.triggerCapture(waitForExternalReady: true);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.phase, ScanMorphPhase.scanning);

    // Stay in scanning well past one sweep because extraction is not ready yet.
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.phase, ScanMorphPhase.scanning);

    controller.markExtractionReady();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 280)));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 450));
    expect(controller.phase, ScanMorphPhase.settled);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('timeline scrubbing and reset clean up cleanly', (
    WidgetTester tester,
  ) async {
    final controller = ScanMorphController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(buildHarness(controller: controller));

    controller.setScrub(0.35);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
    expect(controller.scrubProgress, 0.35);

    controller.setScrub(0.72);
    await tester.pump();
    expect(controller.scrubProgress, 0.72);

    controller.resetToViewfinder();
    await tester.pump();
    expect(controller.scrubProgress, isNull);
    expect(controller.phase, ScanMorphPhase.viewfinder);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cinematic defaults and startImmediately wait cleanly', (
    WidgetTester tester,
  ) async {
    final controller = ScanMorphController();
    addTearDown(controller.dispose);
    final spec = ScanScenarioSpec.of(ScanPreviewScenario.trainPass);

    final stage = ScanMorphStage(
      controller: controller,
      startImmediately: true,
      waitForExternalReady: true,
      scanningStatusText: passIngestStatusLabel(PassIngestPhase.submitting),
      documentAspectRatio: spec.documentAspectRatio,
      sourceDocument: buildPreviewSourceDocument(ScanPreviewScenario.trainPass),
      destinationBuilder: (BuildContext context, double settleProgress) =>
          buildPreviewDestination(
            context: context,
            scenario: ScanPreviewScenario.trainPass,
            brightness: Brightness.dark,
            settleProgress: settleProgress,
            onRetake: () {},
            onPrimaryAction: () {},
          ),
    );
    expect(stage.scanDuration, const Duration(milliseconds: 1650));
    expect(stage.morphDuration, const Duration(milliseconds: 960));

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: Scaffold(body: stage),
        ),
      ),
    );
    await tester.pump();
    expect(controller.phase, ScanMorphPhase.scanning);
    expect(find.text('Extraction in progress…'), findsOneWidget);

    controller.markExtractionReady();
    await tester.pump();
    expect(controller.phase, ScanMorphPhase.settled);
    // Bottom PDF bar should be removed.
    expect(find.text('Original PDF'), findsNothing);
  });

  test('passIngestUsesFileMorph and status labels match phase contract', () {
    expect(
      passIngestStatusLabel(PassIngestPhase.readingSource),
      'Reading document…',
    );
    expect(
      passIngestStatusLabel(PassIngestPhase.submitting),
      'Extraction in progress…',
    );
    expect(
      passIngestStatusLabel(PassIngestPhase.syncingWallet),
      'Securing your pass…',
    );
    expect(
      passIngestUsesFileMorph(
        const PassIngestRunning(
          request: PnrPassIngestRequest('1234567890'),
          phase: PassIngestPhase.submitting,
        ),
      ),
      isFalse,
    );
    expect(
      passIngestUsesFileMorph(
        const PassIngestRunning(
          request: FilePassIngestRequest(
            path: 'nonexistent_ticket_12345.pdf',
            category: PassInputCategory.train,
          ),
          phase: PassIngestPhase.submitting,
        ),
      ),
      isFalse,
    );
  });
}
