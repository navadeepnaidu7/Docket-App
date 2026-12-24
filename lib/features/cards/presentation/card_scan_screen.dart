import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/motion/studio_page_route.dart';
import '../../../core/scanning/live_frame_reader.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_card_bloom.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
import '../../../shared/widgets/scanner/scanner_cropper.dart';
import '../application/card_scan_service.dart';
import '../domain/card_scan_text.dart';
import 'card_review_screen.dart';

enum _Side { front, back }

enum _ScanState { permission, scanning, error }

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
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _controller;
  _ScanState _state = _ScanState.scanning;
  _Side _side = _Side.front;
  bool _capturing = false;
  bool _pickingMedia = false;
  bool _torchOn = false;
  bool _torchSupported = true;
  String _errorMessage = '';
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
    WidgetsBinding.instance.addObserver(this);
    _bloomCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    unawaited(ScanMorphShaders.warmUp());
    unawaited(_requestPermissionAndInit());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_setTorch(false));
    unawaited(_reader?.stop());
    _controller?.dispose();
    _bloomCardImage?.dispose();
    _bloomCtrl.dispose();
    unawaited(_deleteQuiet(_frontPath));
    unawaited(_deleteQuiet(_backPath));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_setTorch(false));
      unawaited(_reader?.stop());
      controller.pausePreview();
    } else if (state == AppLifecycleState.resumed) {
      controller.resumePreview();
      if (_state == _ScanState.scanning && !_capturing && !_pickingMedia) {
        unawaited(_startReading());
      }
    }
  }

  Future<void> _requestPermissionAndInit() async {
    final PermissionStatus status = await Permission.camera.request();
    if (!mounted) return;
    if (status.isGranted) {
      await _initCamera();
    } else {
      setState(() => _state = _ScanState.permission);
    }
  }

  Future<void> _initCamera() async {
    final List<CameraDescription> cameras = await availableCameras();
    if (!mounted) return;
    if (cameras.isEmpty) {
      setState(() {
        _state = _ScanState.error;
        _errorMessage = 'No camera found on this device.';
      });
      return;
    }
    final CameraDescription back = cameras.firstWhere(
      (CameraDescription camera) =>
          camera.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    final CameraController controller = CameraController(
      back,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: liveFrameFormat,
    );
    _controller = controller;
    _reader = LiveFrameReader(controller: controller, onFrame: _readFrame);
    try {
      await controller.initialize();
      if (!mounted) return;
      setState(() => _state = _ScanState.scanning);
      await _startReading();
    } catch (_) {
      if (mounted) {
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'The camera could not start.';
        });
      }
    }
  }

  CardScanConsensus get _votes =>
      _side == _Side.front ? _frontVotes : _backVotes;

  Future<void> _startReading() async {
    _sideStartedAt = DateTime.now();
    await _reader?.start();
  }

  Future<void> _setTorch(bool on) async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (!_torchSupported && on) return;
    try {
      await controller.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      if (mounted && _torchOn != on) {
        setState(() => _torchOn = on);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _torchOn = false;
          if (on) _torchSupported = false;
        });
      }
    }
  }

  Future<void> _toggleTorch() async {
    HapticService.select();
    await _setTorch(!_torchOn);
  }

  Future<void> _readFrame(LiveFrame frame) async {
    if (_state != _ScanState.scanning || _capturing || _pickingMedia) return;
    final _Side side = _side;
    final CardScanFields fields = await CardScanService.readFrame(
      frame,
      _region,
    );
    if (!mounted || side != _side || _capturing || _pickingMedia) return;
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
    final CameraController? controller = _controller;
    if (_capturing ||
        _pickingMedia ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    _capturing = true;
    HapticService.impact();
    setState(() {
      _locked = true;
      _liveAura = 1.0;
    });

    String? rawShotPath;
    String? cardPath;
    ui.Image? croppedImage;
    try {
      await _reader?.stop();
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
        await _deleteQuiet(cropped?.tempPath);
        await _deleteQuiet(rawShotPath);
        return;
      }

      final String? croppedTempPath = cropped?.tempPath;
      final String resolvedPath;
      if (cropped != null && croppedTempPath != null) {
        croppedImage = cropped.image;
        resolvedPath = croppedTempPath;
        cardPath = resolvedPath;
        unawaited(_deleteQuiet(rawShotPath));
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
      await _deleteQuiet(rawShotPath);
      await _deleteQuiet(cardPath);
      if (mounted) {
        _resetBloom();
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'The photo did not take. Try again.';
          _locked = false;
          _liveAura = 0.0;
        });
      }
    } finally {
      _capturing = false;
    }
  }

  Future<void> _pickFromGallery() async {
    if (_capturing || _pickingMedia) return;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    _pickingMedia = true;
    setState(() {});

    String? tempCopy;
    ui.Image? previewImage;
    try {
      await _setTorch(false);
      await _reader?.stop();
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
      );
      if (!mounted) return;
      if (picked == null) {
        if (_state == _ScanState.scanning) unawaited(_startReading());
        return;
      }

      _capturing = true;
      HapticService.impact();
      tempCopy = await copyPickedImageToTemp(
        picked.path,
        prefix: _side == _Side.front ? 'card_front_pick' : 'card_back_pick',
      );
      final Uint8List bytes = await File(tempCopy).readAsBytes();
      previewImage = await decodeImageFromList(bytes);
      if (!mounted) {
        previewImage.dispose();
        await _deleteQuiet(tempCopy);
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
      await _deleteQuiet(tempCopy);
      if (mounted) {
        _resetBloom();
        setState(() {
          _state = _ScanState.error;
          _errorMessage = 'Could not read that photo. Try another one.';
          _locked = false;
          _liveAura = 0.0;
        });
      }
    } finally {
      _capturing = false;
      _pickingMedia = false;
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
      await _deleteQuiet(cardPath);
      return;
    }

    _votes.add(still, weight: 2);
    final CardScanFields fields = preferCardFields(_votes.fields, still);

    if (isFront) {
      final String? previous = _frontPath;
      _frontPath = cardPath;
      _frontFields = fields;
      await _deleteQuiet(previous);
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
      await _startReading();
    } else {
      final String? previous = _backPath;
      _backPath = cardPath;
      _backFields = fields;
      await _deleteQuiet(previous);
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
    await _setTorch(false);
    await _reader?.stop();
    final CardScanFields merged = mergeCardScans(
      _frontFields,
      includeBack ? _backFields : CardScanFields.empty,
    );
    try {
      await _controller?.pausePreview();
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
      await _controller?.resumePreview();
    } catch (_) {}
    if (mounted && _state == _ScanState.scanning) {
      setState(() {
        _locked = false;
        _liveAura = 0.0;
      });
      // Back from the review: read this side afresh rather than firing
      // again on the votes that just opened it.
      _votes.clear();
      await _startReading();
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
    if (_capturing) return;
    if (_side == _Side.back) {
      _toFront();
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _deleteQuiet(String? path) async {
    if (path == null) return;
    try {
      final File file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyleFor(brightness: Brightness.dark),
      child: PopScope(
        canPop: _side == _Side.front && !_capturing,
        onPopInvokedWithResult: (bool didPop, _) {
          if (didPop || _capturing) return;
          if (_side == _Side.back) _toFront();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: switch (_state) {
            _ScanState.permission => _permission(),
            _ScanState.scanning => _scanning(),
            _ScanState.error => _error(),
          },
        ),
      ),
    );
  }

  Widget _scanning() {
    final CameraController? controller = _controller;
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
            text: _capturing
                ? (front ? 'Captured front' : 'Reading details…')
                : _locked
                ? 'Hold still'
                : front
                ? 'Reads automatically when steady'
                : 'Turn the card over in the frame',
            locked: _locked || _capturing,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ScannerActionDock(
            onCapture: _capture,
            onPickMedia: _pickFromGallery,
            onToggleFlash: _toggleTorch,
            flashOn: _torchOn,
            flashAvailable: _torchSupported,
            busy: _capturing || _pickingMedia,
            secondaryLabel: front ? 'Type it instead' : 'This side is blank',
            onSecondaryTap: () => unawaited(_openReview(includeBack: false)),
          ),
        ),
      ],
    );
  }

  Widget _permission() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: CupertinoIcons.xmark,
                semanticLabel: 'Close',
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
            const Spacer(),
            Icon(
              CupertinoIcons.camera,
              color: Colors.white.withValues(alpha: 0.56),
              size: 56,
            ),
            const SizedBox(height: 22),
            Text(
              'Camera access needed',
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Allow camera access to scan your card, or pick a photo from your library.',
              textAlign: TextAlign.center,
              style: AppFonts.ui(
                color: Colors.white.withValues(alpha: 0.64),
                fontSize: 15,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            ScannerOutlineButton(
              label: 'Open Settings',
              primary: true,
              onTap: openAppSettings,
            ),
            const SizedBox(height: 12),
            ScannerOutlineButton(
              label: 'Choose from Photos',
              onTap: _pickFromGallery,
            ),
            const SizedBox(height: 12),
            CupertinoButton(
              onPressed: () => unawaited(_openReview(includeBack: false)),
              child: Text(
                'Type it instead',
                style: AppFonts.ui(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.84),
                ),
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  Widget _error() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: ScannerGlassButton(
                icon: CupertinoIcons.xmark,
                semanticLabel: 'Back',
                onTap: _back,
              ),
            ),
            const Spacer(),
            Text(
              _errorMessage,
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
                setState(() => _state = _ScanState.scanning);
                if (_controller == null || !_controller!.value.isInitialized) {
                  unawaited(_initCamera());
                } else {
                  unawaited(_startReading());
                }
              },
            ),
            const SizedBox(height: 12),
            ScannerOutlineButton(
              label: 'Type it instead',
              onTap: () => unawaited(_openReview(includeBack: false)),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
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
