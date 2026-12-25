import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/scanning/live_frame_reader.dart' show cardGuideRegion;
import '../scan_morph/scan_morph_shaders.dart';
import 'scanner_camera.dart';
import 'scanner_card_bloom.dart';
import 'scanner_chrome.dart';
import 'scanner_cropper.dart';

/// A still from [ScannerCapture.takeAlignedShot].
///
/// The caller owns [image] and the temporary file at [path]. When the crop
/// yields nothing, [path] is the whole photo and the rest is null.
typedef ScannerShot = ({String path, ui.Image? image, Uint8List? pngBytes});

/// The viewfinder, the still photo and the recognition bloom shared by the
/// card, ID and passport scanners. How each one reads stays in its screen.
mixin ScannerCapture<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T>, ScannerCamera<T> {
  /// Width over height of the guide window.
  double get guideAspect;

  /// The guide window as fractions of the upright camera frame.
  Rect guideRegion = const Rect.fromLTRB(0, 0, 1, 1);

  /// Enough has been read for the shutter to fire by itself.
  bool locked = false;
  double liveAura = 0.0;

  late final AnimationController _bloomCtrl;
  ui.Image? _bloomImage;
  bool _bloomFlips = false;

  @override
  void initState() {
    super.initState();
    _bloomCtrl = AnimationController(vsync: this);
    unawaited(ScanMorphShaders.warmUp());
    unawaited(requestPermissionAndInit());
  }

  @override
  void dispose() {
    _bloomImage?.dispose();
    _bloomCtrl.dispose();
    super.dispose();
  }

  // ── Reading state ──────────────────────────────────────────────────────────

  /// Shows how close the live frames are to a full read.
  void showReading({required bool ready, required bool hasSignal}) {
    final double aura = ready ? 1.0 : (hasSignal ? 0.56 : 0.0);
    if (ready == locked && (aura - liveAura).abs() <= 0.05) return;
    setState(() {
      locked = ready;
      liveAura = aura;
    });
  }

  @override
  void failScan(String message) {
    resetBloom();
    locked = false;
    liveAura = 0.0;
    super.failScan(message);
  }

  // ── Photo ──────────────────────────────────────────────────────────────────

  /// Takes a photo and keeps only the card inside the guide window.
  ///
  /// [screenSize] is read by the caller before its first await. Returns null
  /// once the screen is gone; nothing is left on disk then or on an error.
  Future<ScannerShot?> takeAlignedShot({
    required Size screenSize,
    required double bleedFraction,
    required String tempPrefix,
  }) async {
    final String raw = (await camera!.takePicture()).path;
    try {
      final CroppedCardCapture? cropped = await cropCardFromCameraPhoto(
        sourcePath: raw,
        screenSize: screenSize,
        aspectRatio: guideAspect,
        bleedFraction: bleedFraction,
        writeTempFile: true,
        tempPrefix: tempPrefix,
      );
      final String? path = cropped?.tempPath;
      if (!mounted) {
        cropped?.image.dispose();
        await deleteScanFile(path);
        await deleteScanFile(raw);
        return null;
      }
      if (cropped == null || path == null) {
        cropped?.image.dispose();
        return (path: raw, image: null, pngBytes: null);
      }
      unawaited(deleteScanFile(raw));
      return (path: path, image: cropped.image, pngBytes: cropped.pngBytes);
    } catch (_) {
      await deleteScanFile(raw);
      rethrow;
    }
  }

  /// Opens the photo library and returns a private copy of the choice, or null
  /// when nothing was picked. The caller has already set [pickingMedia].
  Future<String?> pickPhotoCopy(String prefix, {bool impact = true}) async {
    await setTorch(false);
    await stopReading();
    final XFile? picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
    );
    if (!mounted) return null;
    if (picked == null) {
      if (phase == ScanPhase.scanning) unawaited(startReading());
      return null;
    }
    capturing = true;
    if (impact) HapticService.impact();
    return copyPickedImageToTemp(picked.path, prefix: prefix);
  }

  // ── Bloom ──────────────────────────────────────────────────────────────────

  /// Freezes [image] in the guide window, taking ownership of it, and floods
  /// it with light up to [peak].
  Future<void> playBloom(
    ui.Image image, {
    double peak = 0.48,
    Duration duration = const Duration(milliseconds: 340),
    bool flips = false,
  }) {
    _bloomImage?.dispose();
    setState(() {
      _bloomImage = image;
      _bloomFlips = flips;
    });
    _bloomCtrl.value = 0.0;
    return moveBloom(peak, duration);
  }

  Future<void> moveBloom(
    double target,
    Duration duration, {
    Curve curve = Curves.easeOutCubic,
  }) => _bloomCtrl.animateTo(target, duration: duration, curve: curve);

  void resetBloom() {
    _bloomCtrl.stop();
    _bloomCtrl.value = 0.0;
    _bloomImage?.dispose();
    _bloomImage = null;
    _bloomFlips = false;
    if (mounted) setState(() {});
  }

  // ── Viewfinder ─────────────────────────────────────────────────────────────

  Widget buildViewfinder({
    required String title,
    required String subtitle,
    required String status,
    required bool statusLocked,
    required VoidCallback onBack,
    required VoidCallback onCapture,
    required VoidCallback onPickMedia,
    IconData backIcon = CupertinoIcons.xmark,
    String? secondaryLabel,
    VoidCallback? onSecondaryTap,
  }) {
    final CameraController? controller = camera;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
    }
    final Size screen = MediaQuery.sizeOf(context);
    final Rect window = scannerGuideRect(screen, aspectRatio: guideAspect);
    guideRegion = cardGuideRegion(
      screen,
      aspect: guideAspect,
      frameAspectRatio: uprightCameraAspectRatio(controller, screen),
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ScannerCameraView(controller: controller),
        CustomPaint(painter: ScannerAlignmentScrim(aspectRatio: guideAspect)),
        AnimatedBuilder(
          animation: _bloomCtrl,
          builder: (BuildContext context, Widget? _) => ScannerCardBloomOverlay(
            cardRect: window,
            liveAura: liveAura,
            bloomProgress: _bloomCtrl.value,
            cardImage: _bloomImage,
            flipOnPeak: _bloomFlips,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ScannerTopBar(backIcon: backIcon, onBack: onBack),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 56,
          left: 28,
          right: 28,
          bottom: screen.height - window.top + 22,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ScannerInstructionHeader(title: title, subtitle: subtitle),
          ),
        ),
        Positioned(
          top: window.bottom + 20,
          left: 28,
          right: 28,
          child: ScannerStatusPill(text: status, locked: statusLocked),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ScannerActionDock(
            onCapture: onCapture,
            onPickMedia: onPickMedia,
            onToggleFlash: toggleTorch,
            flashOn: torchOn,
            flashAvailable: torchSupported,
            busy: capturing || pickingMedia,
            secondaryLabel: secondaryLabel,
            onSecondaryTap: onSecondaryTap,
          ),
        ),
      ],
    );
  }
}
