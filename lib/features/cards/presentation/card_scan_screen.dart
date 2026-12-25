import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/motion/studio_page_route.dart';
import '../../../core/scanning/live_frame_reader.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_camera.dart';
import '../../../shared/widgets/scanner/scanner_card_bloom.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../shared/widgets/scanner/scanner_cropper.dart';
import '../../../shared/widgets/scanner/scanner_message_view.dart';
import '../application/card_scan_service.dart';
import '../domain/card_scan_text.dart';
import 'card_review_screen.dart';

enum _Side { front, back }

/// Two photos, then the review. Nothing is saved from the shutter.
///
/// The front comes first. Once locked or captured, the card is cropped cleanly
/// out of the full camera photo and covered in a split-second prismatic bloom
/// that smoothly hands off to the back side. After the back is captured, the
/// cropped card sweeps through the cinematic scan-and-portal morph straight
/// into [CardReviewScreen].
class CardScanScreen extends StatefulWidget {
  const CardScanScreen({super.key});

  @override
  State<CardScanScreen> createState() => _CardScanScreenState();
}

class _CardScanScreenState extends State<CardScanScreen>
    with
        WidgetsBindingObserver,
        SingleTickerProviderStateMixin,
        ScannerCamera<CardScanScreen> {
  _Side _side = _Side.front;
  String? _frontPath;
  String? _backPath;
  CardScanFields _frontFields = CardScanFields.empty;
  CardScanFields _backFields = CardScanFields.empty;
  LiveFrameReader? _reader;
  final CardScanConsensus _frontVotes = CardScanConsensus();
  final CardScanConsensus _backVotes = CardScanConsensus();
  Rect _region = const Rect.fromLTRB(0, 0, 1, 1);
  DateTime _sideStartedAt = DateTime.now();
  bool _locked = false;
  double _liveAura = 0.0;

  late final AnimationController _bloomCtrl;
  ui.Image? _bloomCardImage;
  bool _bloomFlipOnPeak = false;

  /// Time to turn the card over before the back's frames count, so the
  /// front still in view is not read as the back.
  static const Duration _flipGrace = Duration(milliseconds: 1400);
  static const double _cardAspect = 1.586;

  @override
  void initState() {
    super.initState();
    _bloomCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    unawaited(ScanMorphShaders.warmUp());
    unawaited(requestPermissionAndInit());
  }

  @override
  void dispose() {
    _bloomCardImage?.dispose();
    _bloomCtrl.dispose();
    unawaited(deleteScanFile(_frontPath));
    unawaited(deleteScanFile(_backPath));
    super.dispose();
  }

  @override
  ImageFormatGroup get frameFormat => liveFrameFormat;

  @override
  String cameraFailureMessage(Object error) => 'The camera could not start.';

  @override
  void onCameraCreated(CameraController camera) =>
      _reader = LiveFrameReader(controller: camera, onFrame: _readFrame);

  CardScanConsensus get _votes =>
      _side == _Side.front ? _frontVotes : _backVotes;

  @override
  Future<void> startReading() async {
    _sideStartedAt = DateTime.now();
    await _reader?.start();
  }

  @override
  Future<void> stopReading() async => _reader?.stop();

  Future<void> _readFrame(LiveFrame frame) async {
    if (phase != ScanPhase.scanning || capturing || pickingMedia) return;
    final _Side side = _side;
    final CardScanFields fields = await CardScanService.readFrame(
      frame,
      _region,
    );
    if (!mounted || side != _side || capturing || pickingMedia) return;
    if (side == _Side.back) {
      if (DateTime.now().difference(_sideStartedAt) < _flipGrace) return;
      // The front's own number seen again means the card has not been
      // turned over yet.
      if (fields.number.isNotEmpty && fields.number == _frontFields.number) {
        return;
      }
    }
    _votes.add(fields);
    final bool hasSignal =
        fields.number.isNotEmpty ||
        fields.holderName.isNotEmpty ||
        fields.expiryMonth != null ||
        fields.cvv.isNotEmpty;
    final bool ready = side == _Side.front
        ? _frontVotes.frontReady
        : _backVotes.backReady;
    final double targetAura = ready ? 1.0 : (hasSignal ? 0.56 : 0.0);
    if (ready != _locked || (targetAura - _liveAura).abs() > 0.05) {
      setState(() {
        _locked = ready;
        _liveAura = targetAura;
      });
    }
    if (ready) unawaited(_capture());
  }

  Future<void> _capture() async {
    final CameraController? controller = camera;
    if (capturing ||
        pickingMedia ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    capturing = true;
    HapticService.impact();
    setState(() {
      _locked = true;
      _liveAura = 1.0;
    });

    String? rawShotPath;
    String? cardPath;
    ui.Image? croppedImage;
    try {
      await stopReading();
      final XFile shot = await controller.takePicture();
      rawShotPath = shot.path;

      // Isolate strictly the aligned card out of the full camera frame.
      final CroppedCardCapture? cropped = await cropCardFromCameraPhoto(
        sourcePath: rawShotPath,
        screenSize: screenSize,
        aspectRatio: _cardAspect,
        bleedFraction: 0.02,
        writeTempFile: true,
        tempPrefix: _side == _Side.front ? 'card_front' : 'card_back',
      );
      if (!mounted) {
        cropped?.image.dispose();
        await deleteScanFile(cropped?.tempPath);
        await deleteScanFile(rawShotPath);
        return;
      }

      final String? croppedTempPath = cropped?.tempPath;
      final String resolvedPath;
      if (cropped != null && croppedTempPath != null) {
        croppedImage = cropped.image;
        resolvedPath = croppedTempPath;
        cardPath = resolvedPath;
        unawaited(deleteScanFile(rawShotPath));
        rawShotPath = null;
      } else {
        cropped?.image.dispose();
        resolvedPath = rawShotPath;
        cardPath = resolvedPath;
        rawShotPath = null;
        final Uint8List rawBytes = await File(resolvedPath).readAsBytes();
        croppedImage = await decodeImageFromList(rawBytes);
      }

      await _completeCapturedSide(
        cardPath: resolvedPath,
        previewImage: croppedImage,
        reduceMotion: reduceMotion,
      );
      croppedImage = null;
      cardPath = null;
    } catch (_) {
      croppedImage?.dispose();
      await deleteScanFile(rawShotPath);
      await deleteScanFile(cardPath);
      if (mounted) {
        _resetBloom();
        setState(() {
          phase = ScanPhase.error;
          errorMessage = 'The photo did not take. Try again.';
          _locked = false;
          _liveAura = 0.0;
        });
      }
    } finally {
      capturing = false;
    }
  }

  Future<void> _pickFromGallery() async {
    if (capturing || pickingMedia) return;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    pickingMedia = true;
    setState(() {});

    String? tempCopy;
    ui.Image? previewImage;
    try {
      await setTorch(false);
      await stopReading();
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
      tempCopy = await copyPickedImageToTemp(
        picked.path,
        prefix: _side == _Side.front ? 'card_front_pick' : 'card_back_pick',
      );
      final Uint8List bytes = await File(tempCopy).readAsBytes();
      previewImage = await decodeImageFromList(bytes);
      if (!mounted) {
        previewImage.dispose();
        await deleteScanFile(tempCopy);
        return;
      }

      await _completeCapturedSide(
        cardPath: tempCopy,
        previewImage: previewImage,
        reduceMotion: reduceMotion,
      );
      previewImage = null;
      tempCopy = null;
    } catch (_) {
      previewImage?.dispose();
      await deleteScanFile(tempCopy);
      if (mounted) {
        _resetBloom();
        setState(() {
          phase = ScanPhase.error;
          errorMessage = 'Could not read that photo. Try another one.';
          _locked = false;
          _liveAura = 0.0;
        });
      }
    } finally {
      capturing = false;
      pickingMedia = false;
      if (mounted) setState(() {});
    }
  }

  /// Runs OCR in parallel with the split-second prismatic bloom over the card
  /// window, then transitions seamlessly to the back side (front) or opens the
  /// cinematic portal morph into [CardReviewScreen] (back).
  Future<void> _completeCapturedSide({
    required String cardPath,
    required ui.Image? previewImage,
    required bool reduceMotion,
  }) async {
    final bool isFront = _side == _Side.front;
    final Future<CardScanFields> ocrFuture = CardScanService.readFile(cardPath);

    if (!reduceMotion && previewImage != null) {
      _bloomCardImage?.dispose();
      setState(() {
        _bloomCardImage = previewImage;
        _bloomFlipOnPeak = isFront;
      });
      _bloomCtrl.value = 0.0;
      // Split-second surge: prismatic gradient floods and covers the card.
      await _bloomCtrl.animateTo(
        0.46,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      previewImage?.dispose();
    }

    final CardScanFields still = await ocrFuture;
    if (!mounted) {
      await deleteScanFile(cardPath);
      return;
    }

    _votes.add(still, weight: 2);
    final CardScanFields fields = preferCardFields(_votes.fields, still);

    if (isFront) {
      final String? previous = _frontPath;
      _frontPath = cardPath;
      _frontFields = fields;
      await deleteScanFile(previous);
      if (!mounted) return;

      HapticService.select();
      // Flip the Apple-style instruction cleanly while the card is covered by
      // the peak prismatic bloom, then dissolve back to the live viewfinder.
      setState(() {
        _side = _Side.back;
        _locked = false;
        _liveAura = 0.0;
      });

      if (!reduceMotion && _bloomCardImage != null) {
        await _bloomCtrl.animateTo(
          1.0,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
      }
      if (!mounted) return;
      _resetBloom();
      await startReading();
    } else {
      final String? previous = _backPath;
      _backPath = cardPath;
      _backFields = fields;
      await deleteScanFile(previous);
      if (!mounted) return;

      if (!reduceMotion && _bloomCardImage != null) {
        // Hold peak luminous sheen briefly before morphing into review.
        await _bloomCtrl.animateTo(
          0.56,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
        );
      }
      if (!mounted) return;
      await _openReview();
    }
  }

  void _resetBloom() {
    _bloomCtrl.stop();
    _bloomCtrl.value = 0.0;
    _bloomCardImage?.dispose();
    _bloomCardImage = null;
    _bloomFlipOnPeak = false;
    if (mounted) setState(() {});
  }

  Future<void> _openReview({bool includeBack = true}) async {
    await setTorch(false);
    await stopReading();
    final CardScanFields merged = mergeCardScans(
      _frontFields,
      includeBack ? _backFields : CardScanFields.empty,
    );
    try {
      await camera?.pausePreview();
    } catch (_) {}
    if (!mounted) return;
    final Widget review = CardReviewScreen(
      number: merged.number,
      holderName: merged.holderName,
      expiryMonth: merged.expiryMonth,
      expiryYear: merged.expiryYear,
      cvv: merged.cvv,
      frontPath: _frontPath,
      backPath: includeBack ? _backPath : null,
      fromScan: true,
    );

    final String? morphSourcePath = _frontPath;
    if (morphSourcePath != null && File(morphSourcePath).existsSync()) {
      await Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => _CardMorphReviewHost(
            imagePath: morphSourcePath,
            reviewScreen: review,
          ),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    } else {
      await Navigator.of(
        context,
      ).push(studioPageRoute<void>(builder: (_) => review));
    }
    if (!mounted) return;
    _resetBloom();
    try {
      await camera?.resumePreview();
    } catch (_) {}
    if (mounted && phase == ScanPhase.scanning) {
      setState(() {
        _locked = false;
        _liveAura = 0.0;
      });
      // Back from the review: read this side afresh rather than firing
      // again on the votes that just opened it.
      _votes.clear();
      await startReading();
    }
  }

  void _toFront() {
    _backVotes.clear();
    _frontVotes.clear();
    _resetBloom();
    setState(() {
      _side = _Side.front;
      _locked = false;
      _liveAura = 0.0;
    });
    _sideStartedAt = DateTime.now();
  }

  void _back() {
    if (capturing) return;
    if (_side == _Side.back) {
      _toFront();
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyleFor(brightness: Brightness.dark),
      child: PopScope(
        canPop: _side == _Side.front && !capturing,
        onPopInvokedWithResult: (bool didPop, _) {
          if (didPop || capturing) return;
          if (_side == _Side.back) _toFront();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: switch (phase) {
            ScanPhase.permission => _permission(),
            ScanPhase.scanning || ScanPhase.morphing => _scanning(),
            ScanPhase.error => _error(),
          },
        ),
      ),
    );
  }

  Widget _scanning() {
    final CameraController? controller = camera;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
    }
    final Size screenSize = MediaQuery.sizeOf(context);
    final double safeTop = MediaQuery.paddingOf(context).top;
    final bool front = _side == _Side.front;
    final Rect cardRect = scannerGuideRect(
      screenSize,
      aspectRatio: _cardAspect,
    );
    _region = cardGuideRegion(
      screenSize,
      aspect: _cardAspect,
      frameAspectRatio: uprightCameraAspectRatio(controller, screenSize),
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ScannerCameraView(controller: controller),
        const CustomPaint(
          painter: ScannerAlignmentScrim(aspectRatio: _cardAspect),
        ),
        AnimatedBuilder(
          animation: _bloomCtrl,
          builder: (BuildContext context, Widget? _) {
            return ScannerCardBloomOverlay(
              cardRect: cardRect,
              cornerRadius: 18.0,
              liveAura: _liveAura,
              bloomProgress: _bloomCtrl.value,
              cardImage: _bloomCardImage,
              flipOnPeak: _bloomFlipOnPeak,
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ScannerTopBar(
            backIcon: front
                ? CupertinoIcons.xmark
                : CupertinoIcons.chevron_back,
            onBack: _back,
          ),
        ),
        Positioned(
          top: safeTop + 56,
          left: 28,
          right: 28,
          bottom: screenSize.height - cardRect.top + 22,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ScannerInstructionHeader(
              title: front ? 'Scan your card' : 'Flip your card',
              subtitle: front
                  ? 'Position the front inside the frame.'
                  : 'Show the back to read the remaining details.',
            ),
          ),
        ),
        Positioned(
          top: cardRect.bottom + 20,
          left: 28,
          right: 28,
          child: ScannerStatusPill(
            text: capturing
                ? (front ? 'Captured front' : 'Reading details…')
                : _locked
                ? 'Hold still'
                : front
                ? 'Reads automatically when steady'
                : 'Turn the card over in the frame',
            locked: _locked || capturing,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ScannerActionDock(
            onCapture: _capture,
            onPickMedia: _pickFromGallery,
            onToggleFlash: toggleTorch,
            flashOn: torchOn,
            flashAvailable: torchSupported,
            busy: capturing || pickingMedia,
            secondaryLabel: front ? 'Type it instead' : 'This side is blank',
            onSecondaryTap: _typeInstead,
          ),
        ),
      ],
    );
  }

  void _typeInstead() => unawaited(_openReview(includeBack: false));

  Widget _permission() => ScannerPermissionView(
    message:
        'Allow camera access to scan your card, or pick a photo from your library.',
    closeLabel: 'Close',
    settingsLabel: 'Open Settings',
    manualLabel: 'Type it instead',
    onClose: () => Navigator.of(context).pop(),
    onPickMedia: _pickFromGallery,
    onManual: _typeInstead,
  );

  Widget _error() => ScannerMessageView(
    closeLabel: 'Back',
    onClose: _back,
    children: <Widget>[
      Text(
        errorMessage,
        textAlign: TextAlign.center,
        style: AppFonts.ui(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 24),
      ScannerOutlineButton(
        label: 'Try again',
        primary: true,
        onTap: () {
          setState(() => phase = ScanPhase.scanning);
          unawaited(cameraReady ? startReading() : initCamera());
        },
      ),
      const SizedBox(height: 12),
      ScannerOutlineButton(label: 'Type it instead', onTap: _typeInstead),
    ],
  );
}

/// Plays the cinematic scan sweep over the cleanly cropped card photo and
/// portal-morphs directly into the live [CardReviewScreen].
class _CardMorphReviewHost extends StatefulWidget {
  const _CardMorphReviewHost({
    required this.imagePath,
    required this.reviewScreen,
  });

  final String imagePath;
  final Widget reviewScreen;

  @override
  State<_CardMorphReviewHost> createState() => _CardMorphReviewHostState();
}

class _CardMorphReviewHostState extends State<_CardMorphReviewHost> {
  final ScanMorphController _morphController = ScanMorphController();
  ui.Image? _cardImage;
  double _aspect = 1.586;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _cardImage?.dispose();
    _morphController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await ScanMorphShaders.warmUp();
      final bytes = await File(widget.imagePath).readAsBytes();
      final ui.Image decoded = await decodeImageFromList(bytes);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      setState(() {
        _cardImage = decoded;
        _aspect = (decoded.width / decoded.height).clamp(0.65, 1.85);
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.reviewScreen;
    final ui.Image? image = _cardImage;
    if (image == null) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: ScanMorphStage(
        controller: _morphController,
        startImmediately: true,
        sourceImage: image,
        documentAspectRatio: _aspect,
        documentWidthFactor: _aspect >= 1.1 ? 0.88 : 0.70,
        documentCornerRadius: 16,
        scanningStatusText: 'Securing card details…',
        destinationBrightness: Theme.of(context).brightness,
        sourceDocument: RawImage(image: image, fit: BoxFit.cover),
        destinationBuilder: (_, _) => widget.reviewScreen,
      ),
    );
  }
}
