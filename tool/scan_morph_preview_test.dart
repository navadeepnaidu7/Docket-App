// Render with: flutter test tool/scan_morph_preview_test.dart --update-goldens
// Outputs go to build/scan-morph-preview, outside the checked-in golden suite.
import 'package:docket/features/scan_preview/scan_preview_documents.dart';
import 'package:docket/shared/widgets/scan_morph/scan_morph_shaders.dart';
import 'package:docket/shared/widgets/scan_morph/scan_morph_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> captureStrip(
    WidgetTester tester, {
    required String name,
    required ScanPreviewScenario scenario,
    required Brightness brightness,
    required List<double> stops,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bundle = await tester.runAsync(ScanMorphShaders.warmUp);
    expect(
      bundle,
      isNotNull,
      reason: 'GLSL shaders must compile in test shell',
    );

    final controller = ScanMorphController();
    addTearDown(controller.dispose);
    final spec = ScanScenarioSpec.of(scenario);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          backgroundColor: Colors.black,
          body: ScanMorphStage(
            controller: controller,
            documentAspectRatio: spec.documentAspectRatio,
            documentWidthFactor: spec.documentWidthFactor,
            documentCornerRadius: spec.documentCornerRadius,
            highlightBoxes: spec.highlightBoxes,
            viewfinderTitle: spec.viewfinderTitle,
            viewfinderBadge: spec.viewfinderBadge,
            destinationBrightness: brightness,
            sourceDocument: buildPreviewSourceDocument(scenario),
            destinationBuilder: (BuildContext context, double settleProgress) {
              return buildPreviewDestination(
                context: context,
                scenario: scenario,
                brightness: brightness,
                settleProgress: settleProgress,
                onRetake: () {},
                onPrimaryAction: () {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    // Let bundled GoogleFonts and card assets settle before snapshotting.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 50));

    // Prime source + before/after snapshots once via scrub preparation.
    controller.setScrub(0.32);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();

    for (final double t in stops) {
      controller.setScrub(t);
      await tester.pump(const Duration(milliseconds: 32));
      final String tag = (t * 100).round().toString().padLeft(3, '0');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../build/scan-morph-preview/${name}_$tag.png'),
      );
    }

    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets('render train pass morph frames (dark)', (tester) async {
    await captureStrip(
      tester,
      name: 'train_dark',
      scenario: ScanPreviewScenario.trainPass,
      brightness: Brightness.dark,
      stops: const <double>[0.26, 0.42, 0.64, 0.70, 0.76, 0.84, 1.0],
    );
  });

  testWidgets('render pan id morph frames (dark)', (tester) async {
    await captureStrip(
      tester,
      name: 'pan_dark',
      scenario: ScanPreviewScenario.panId,
      brightness: Brightness.dark,
      stops: const <double>[0.34, 0.68, 0.75, 1.0],
    );
  });

  testWidgets('render pan id morph frames (light)', (tester) async {
    await captureStrip(
      tester,
      name: 'pan_light',
      scenario: ScanPreviewScenario.panId,
      brightness: Brightness.light,
      stops: const <double>[0.34, 0.68, 0.75, 1.0],
    );
  });
}
