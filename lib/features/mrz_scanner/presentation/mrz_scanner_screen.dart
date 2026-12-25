import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_camera.dart';
import '../../../shared/widgets/scanner/scanner_card_bloom.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../shared/widgets/scanner/scanner_cropper.dart';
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
        ScannerCamera<MrzScannerScreen> {
  /// Drives the automatic capture loop alongside the manual shutter.
  Timer? _autoScan;
  int _attempts = 0;
  String? _capturedImagePath;
  final ScanMorphController _morphController = ScanMorphController();
  ui.Image? _capturedImage;
  double _capturedAspect = 1.42;
  MrzResult? _verifiedResult;

  late final AnimationController _bloomCtrl;
  ui.Image? _bloomCardImage;
  double _liveAura = 0.0;

  static const double _passportAspect = 1.42;

  @override
  void initState() {
    super.initState();
    _bloomCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    unawaited(ScanMorphShaders.warmUp());
    requestPermissionAndInit();
  }

  @override
  void dispose() {
    _bloomCardImage?.dispose();
    _bloomCtrl.dispose();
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

  void _resetBloom() {
    _bloomCtrl.stop();
    _bloomCtrl.value = 0.0;
    _bloomCardImage?.dispose();
    _bloomCardImage = null;
  }

  Future<void> _capture({bool auto = false}) async {
    if (capturing || pickingMedia || !cameraReady) return;
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    capturing = true;
    if (!auto) {
      HapticService.impact();
      setState(() => _liveAura = 0.85);
    }

    String? rawShotPath;
    String? croppedPath;
    ui.Image? croppedImage;
    try {
      final xFile = await camera!.takePicture();
      rawShotPath = xFile.path;

      // Isolate strictly the aligned passport photo page so Pass 2's bottom
      // 22% crop hits the actual MRZ lines instead of background clutter.
      final CroppedCardCapture? cropped = await cropCardFromCameraPhoto(
        sourcePath: rawShotPath,
        screenSize: screenSize,
        aspectRatio: _passportAspect,
        bleedFraction: 0.03,
        writeTempFile: true,
        tempPrefix: 'mrz_page',
      );
      if (!mounted) {
        cropped?.image.dispose();
        await deleteScanFile(cropped?.tempPath);
        await deleteScanFile(rawShotPath);
        return;
      }

      late final String readPath;
      if (cropped != null && cropped.tempPath != null) {
        croppedPath = cropped.tempPath;
        croppedImage = cropped.image;
        readPath = croppedPath!;
        unawaited(deleteScanFile(rawShotPath));
        rawShotPath = null;
      } else {
        cropped?.image.dispose();
        readPath = rawShotPath;
        rawShotPath = null;
      }

      final result = await MrzScannerService.processImage(readPath);
      if (!mounted) {
        croppedImage?.dispose();
        await deleteScanFile(croppedPath);
        return;
      }
      if (result != null) {
        unawaited(stopReading());
        _capturedImagePath = readPath;
        await _finishWithMatch(
          result: result,
          imagePath: readPath,
          bloomImage: croppedImage,
          reduceMotion: reduceMotion,
        );
        croppedImage = null;
        croppedPath = null;
      } else if (auto) {
        croppedImage?.dispose();
        await deleteScanFile(croppedPath);
        _attempts++;
        if (_attempts >= 8) {
          unawaited(stopReading());
          setState(() {
            phase = ScanPhase.error;
            errorMessage =
                'Could not read the passport.\nLay it flat in good light, '
                'with the two lines of code at the bottom inside the frame.';
            _liveAura = 0.0;
          });
        }
      } else {
        croppedImage?.dispose();
        await deleteScanFile(croppedPath);
        setState(() {
          phase = ScanPhase.error;
          errorMessage =
              'Could not detect passport data.\nEnsure the passport is flat, well-lit, and fully visible.';
          _liveAura = 0.0;
        });
      }
    } catch (_) {
      croppedImage?.dispose();
      await deleteScanFile(rawShotPath);
      await deleteScanFile(croppedPath);
      if (mounted && !auto) {
        setState(() {
          phase = ScanPhase.error;
          errorMessage = 'Capture failed. Please try again.';
          _liveAura = 0.0;
        });
      }
    } finally {
      capturing = false;
      if (mounted && phase == ScanPhase.scanning && !auto) {
        setState(() => _liveAura = 0.0);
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
      unawaited(stopReading());
      await setTorch(false);
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
      );
      if (!mounted) return;
      if (picked == null) {
        if (phase == ScanPhase.scanning) unawaited(startReading());
        return;
      }

      capturing = true;
      HapticService.impact();
      tempCopy = await copyPickedImageToTemp(picked.path, prefix: 'mrz_pick');
      final result = await MrzScannerService.processImage(tempCopy);
      if (!mounted) {
        await deleteScanFile(tempCopy);
        return;
      }
      if (result != null) {
        _capturedImagePath = tempCopy;
        final Uint8List bytes = await File(tempCopy).readAsBytes();
        final ui.Image decoded = await decodeImageFromList(bytes);
        if (!mounted) {
          decoded.dispose();
          return;
        }
        await _finishWithMatch(
          result: result,
          imagePath: tempCopy,
          bloomImage: decoded,
          reduceMotion: reduceMotion,
        );
        tempCopy = null;
      } else {
        await deleteScanFile(tempCopy);
        setState(() {
          phase = ScanPhase.error;
          errorMessage =
              'Could not find the passport code in that photo.\nMake sure both bottom lines are crisp and unobstructed.';
          _liveAura = 0.0;
        });
      }
    } catch (_) {
      await deleteScanFile(tempCopy);
      if (mounted) {
        setState(() {
          phase = ScanPhase.error;
          errorMessage = 'Could not read that photo. Try another one.';
          _liveAura = 0.0;
        });
      }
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
    final MrzResult resolved = result.copyWith(
      capturedImagePath: _capturedImagePath ?? imagePath,
    );
    if (reduceMotion) {
      bloomImage?.dispose();
      if (mounted) Navigator.of(context).pop(resolved);
      return;
    }

    try {
      // Split-second prismatic recognition bloom right inside the passport window.
      if (bloomImage != null) {
        _bloomCardImage?.dispose();
        setState(() {
          _bloomCardImage = bloomImage;
          _liveAura = 1.0;
        });
        _bloomCtrl.value = 0.0;
        await _bloomCtrl.animateTo(
          0.48,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        );
        if (!mounted) return;
      }

      // The morph keeps the pixels already decoded for the bloom, which
      // disposes its own handle.
      final ui.Image decoded =
          bloomImage?.clone() ??
          await decodeImageFromList(await File(imagePath).readAsBytes());
      if (!mounted) {
        decoded.dispose();
        return;
      }
      _resetBloom();
      _capturedImage?.dispose();
      _capturedImage = decoded;
      _capturedAspect = (decoded.width / decoded.height).clamp(0.65, 1.85);
      _verifiedResult = resolved;
      setState(() => phase = ScanPhase.morphing);
    } catch (_) {
      _resetBloom();
      if (mounted) Navigator.of(context).pop(resolved);
    }
  }

  void _retake() {
    _resetBloom();
    setState(() {
      phase = ScanPhase.scanning;
      _capturedImagePath = null;
      errorMessage = '';
      _liveAura = 0.0;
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

  Widget _buildScanning() {
    final CameraController? controller = camera;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
    }
    final Size screenSize = MediaQuery.sizeOf(context);
    final double safeTop = MediaQuery.paddingOf(context).top;
    final Rect pageRect = scannerGuideRect(
      screenSize,
      aspectRatio: _passportAspect,
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ScannerCameraView(controller: controller),
        const CustomPaint(
          painter: ScannerAlignmentScrim(aspectRatio: _passportAspect),
        ),
        AnimatedBuilder(
          animation: _bloomCtrl,
          builder: (BuildContext context, Widget? _) {
            return ScannerCardBloomOverlay(
              cardRect: pageRect,
              cornerRadius: 18.0,
              liveAura: _liveAura,
              bloomProgress: _bloomCtrl.value,
              cardImage: _bloomCardImage,
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ScannerTopBar(onBack: _close),
        ),
        Positioned(
          top: safeTop + 56,
          left: 28,
          right: 28,
          bottom: screenSize.height - pageRect.top + 22,
          child: const Align(
            alignment: Alignment.bottomCenter,
            child: ScannerInstructionHeader(
              title: 'Scan passport',
              subtitle: 'Position the photo page inside the frame.',
            ),
          ),
        ),
        Positioned(
          top: pageRect.bottom + 20,
          left: 28,
          right: 28,
          child: ScannerStatusPill(
            text: capturing ? 'Reading passport…' : 'Looking for the MRZ strip',
            locked: _liveAura > 0.5,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ScannerActionDock(
            onCapture: () => _capture(auto: false),
            onPickMedia: _pickFromGallery,
            onToggleFlash: toggleTorch,
            flashOn: torchOn,
            flashAvailable: torchSupported,
            busy: capturing || pickingMedia,
            secondaryLabel: 'Enter manually',
            onSecondaryTap: _close,
          ),
        ),
      ],
    );
  }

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
