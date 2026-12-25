import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_camera.dart';
import '../../../shared/widgets/scanner/scanner_capture.dart';
import '../../../shared/widgets/scanner/scanner_message_view.dart';
import '../application/mrz_scanner_service.dart';
import '../domain/mrz_result.dart';

/// The screen returns a raw [MrzResult]; confirming it is the flow's job,
/// so there is no review state here any more.
class MrzScannerScreen extends StatefulWidget {
  const MrzScannerScreen({super.key});

  @override
  State<MrzScannerScreen> createState() => _MrzScannerScreenState();
}

class _MrzScannerScreenState extends State<MrzScannerScreen>
    with
        WidgetsBindingObserver,
        SingleTickerProviderStateMixin,
        ScannerCamera<MrzScannerScreen>,
        ScannerCapture<MrzScannerScreen> {
  /// Drives the automatic capture loop alongside the manual shutter.
  Timer? _autoScan;
  int _attempts = 0;
  final ScanMorphController _morphController = ScanMorphController();
  ui.Image? _capturedImage;
  double _capturedAspect = 1.42;
  MrzResult? _verifiedResult;

  @override
  double get guideAspect => 1.42;

  @override
  void dispose() {
    _capturedImage?.dispose();
    _morphController.dispose();
    // MrzScannerService owns an app-lifetime recogniser; nothing to close.
    super.dispose();
  }

  // ── Capture & Media Pick ───────────────────────────────────────────────────

  @override
  Future<void> startReading() async {
    _autoScan?.cancel();
    _attempts = 0;
    _autoScan = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (!mounted ||
          phase != ScanPhase.scanning ||
          capturing ||
          pickingMedia) {
        return;
      }
      _capture(auto: true);
    });
  }

  @override
  Future<void> stopReading() async {
    _autoScan?.cancel();
    _autoScan = null;
  }

  Future<void> _capture({bool auto = false}) async {
    if (capturing || pickingMedia || !cameraReady) return;
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    capturing = true;
    if (!auto) {
      HapticService.impact();
      setState(() => liveAura = 0.85);
    }

    String? shotPath;
    ui.Image? shotImage;
    try {
      // Isolate strictly the aligned passport photo page so Pass 2's bottom
      // 22% crop hits the actual MRZ lines instead of background clutter.
      final ScannerShot? shot = await takeAlignedShot(
        screenSize: screenSize,
        bleedFraction: 0.03,
        tempPrefix: 'mrz_page',
      );
      if (shot == null) return;
      shotPath = shot.path;
      shotImage = shot.image;

      final result = await MrzScannerService.processImage(shot.path);
      if (mounted && result != null) {
        shotPath = null;
        shotImage = null;
        unawaited(stopReading());
        await _finishWithMatch(
          result: result,
          imagePath: shot.path,
          bloomImage: shot.image,
          reduceMotion: reduceMotion,
        );
        return;
      }
      shotImage?.dispose();
      shotImage = null;
      await deleteScanFile(shotPath);
      if (!mounted) return;
      if (!auto) {
        failScan(
          'Could not detect passport data.\nEnsure the passport is flat, well-lit, and fully visible.',
        );
      } else if (++_attempts >= 8) {
        unawaited(stopReading());
        failScan(
          'Could not read the passport.\nLay it flat in good light, '
          'with the two lines of code at the bottom inside the frame.',
        );
      }
    } catch (_) {
      shotImage?.dispose();
      await deleteScanFile(shotPath);
      if (mounted && !auto) failScan('Capture failed. Please try again.');
    } finally {
      capturing = false;
      if (mounted && phase == ScanPhase.scanning && !auto) {
        setState(() => liveAura = 0.0);
      }
    }
  }

  Future<void> _pickFromGallery() async {
    if (capturing || pickingMedia) return;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    pickingMedia = true;
    setState(() {});

    String? tempCopy;
    try {
      tempCopy = await pickPhotoCopy('mrz_pick');
      if (tempCopy == null) return;
      final result = await MrzScannerService.processImage(tempCopy);
      if (result == null || !mounted) {
        await deleteScanFile(tempCopy);
        if (mounted) {
          failScan(
            'Could not find the passport code in that photo.\nMake sure both bottom lines are crisp and unobstructed.',
          );
        }
        return;
      }
      final ui.Image decoded = await decodeScanFile(tempCopy);
      if (!mounted) {
        decoded.dispose();
        await deleteScanFile(tempCopy);
        return;
      }
      await _finishWithMatch(
        result: result,
        imagePath: tempCopy,
        bloomImage: decoded,
        reduceMotion: reduceMotion,
      );
      tempCopy = null;
    } catch (_) {
      await deleteScanFile(tempCopy);
      if (mounted) failScan('Could not read that photo. Try another one.');
    } finally {
      capturing = false;
      pickingMedia = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _finishWithMatch({
    required MrzResult result,
    required String imagePath,
    required ui.Image? bloomImage,
    required bool reduceMotion,
  }) async {
    HapticService.success();
    await setTorch(false);
    final MrzResult resolved = result.copyWith(capturedImagePath: imagePath);
    if (reduceMotion) {
      bloomImage?.dispose();
      if (mounted) Navigator.of(context).pop(resolved);
      return;
    }

    try {
      // Split-second prismatic recognition bloom right inside the passport window.
      if (bloomImage != null) {
        liveAura = 1.0;
        await playBloom(bloomImage);
        if (!mounted) return;
      }

      // The morph keeps the pixels already decoded for the bloom, which
      // disposes its own handle.
      final ui.Image decoded =
          bloomImage?.clone() ?? await decodeScanFile(imagePath);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      resetBloom();
      _capturedImage?.dispose();
      _capturedImage = decoded;
      _capturedAspect = (decoded.width / decoded.height).clamp(0.65, 1.85);
      _verifiedResult = resolved;
      setState(() => phase = ScanPhase.morphing);
    } catch (_) {
      resetBloom();
      if (mounted) Navigator.of(context).pop(resolved);
    }
  }

  void _retake() {
    resetBloom();
    setState(() {
      phase = ScanPhase.scanning;
      errorMessage = '';
      liveAura = 0.0;
    });
    unawaited(cameraReady ? startReading() : initCamera());
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyleFor(brightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: switch (phase) {
          ScanPhase.permission => _buildPermissionDenied(),
          ScanPhase.scanning => _buildScanning(),
          ScanPhase.morphing => _buildMorphing(context),
          ScanPhase.error => _buildError(),
        },
      ),
    );
  }

  Widget _buildMorphing(BuildContext context) {
    final ui.Image? image = _capturedImage;
    final MrzResult? result = _verifiedResult;
    if (image == null || result == null) {
      return const ColoredBox(color: Colors.black);
    }
    final Brightness b = Theme.of(context).brightness;
    final Color bg = AppTheme.background(b);
    final Color ink = AppTheme.ink(b);
    final Color muted = ink.withValues(alpha: 0.56);

    return ScanMorphStage(
      controller: _morphController,
      startImmediately: true,
      sourceImage: image,
      documentAspectRatio: _capturedAspect,
      documentWidthFactor: _capturedAspect >= 1.1 ? 0.88 : 0.72,
      documentCornerRadius: 16,
      highlightBoxes: const <Rect>[Rect.fromLTRB(0.05, 0.74, 0.95, 0.92)],
      scanningStatusText: 'Securing passport details…',
      destinationBrightness: b,
      sourceDocument: RawImage(image: image, fit: BoxFit.cover),
      onSettled: () {
        if (mounted) Navigator.of(context).pop(result);
      },
      destinationBuilder: (BuildContext context, double _) {
        return ColoredBox(
          color: bg,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: AppTheme.success,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Passport details read',
                  style: AppFonts.ui(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Opening confirmation…',
                  style: AppFonts.ui(fontSize: 14, color: muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── SCANNING STATE ─────────────────────────────────────────────────────────

  Widget _buildScanning() => buildViewfinder(
    title: 'Scan passport',
    subtitle: 'Position the photo page inside the frame.',
    status: capturing ? 'Reading passport…' : 'Looking for the MRZ strip',
    statusLocked: liveAura > 0.5,
    onBack: _close,
    onCapture: _capture,
    onPickMedia: _pickFromGallery,
    secondaryLabel: 'Enter manually',
    onSecondaryTap: _close,
  );

  // ── MESSAGES ───────────────────────────────────────────────────────────────

  Widget _buildError() => ScannerErrorView(
    title: 'Could not read passport',
    message: errorMessage,
    onClose: _close,
    onRetry: _retake,
    onPickMedia: _pickFromGallery,
  );

  Widget _buildPermissionDenied() => ScannerPermissionView(
    message:
        'Allow camera access to scan your passport, or pick a photo from your library.',
    onClose: _close,
    onPickMedia: _pickFromGallery,
    onManual: _close,
  );

  void _close() => Navigator.of(context).pop();
}
