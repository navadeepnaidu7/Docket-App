import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/motion/studio_page_route.dart';
import '../../../core/scanning/live_frame_reader.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/scan_morph/scan_morph_shaders.dart';
import '../../../shared/widgets/scan_morph/scan_morph_stage.dart';
import '../../../shared/widgets/scanner/scanner_camera.dart';
import '../../../shared/widgets/scanner/scanner_capture.dart';
import '../../../shared/widgets/scanner/scanner_chrome.dart';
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
        ScannerCamera<CardScanScreen>,
        ScannerCapture<CardScanScreen> {
  _Side _side = _Side.front;
  String? _frontPath;
  String? _backPath;
  CardScanFields _frontFields = CardScanFields.empty;
  CardScanFields _backFields = CardScanFields.empty;
  LiveFrameReader? _reader;
  final CardScanConsensus _frontVotes = CardScanConsensus();
  final CardScanConsensus _backVotes = CardScanConsensus();
  DateTime _sideStartedAt = DateTime.now();

  /// Time to turn the card over before the back's frames count, so the
  /// front still in view is not read as the back.
  static const Duration _flipGrace = Duration(milliseconds: 1400);

  @override
  double get guideAspect => 1.586;

  @override
  void dispose() {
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
      guideRegion,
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
    showReading(ready: ready, hasSignal: hasSignal);
    if (ready) unawaited(_capture());
  }

  Future<void> _capture() async {
    if (capturing || pickingMedia || !cameraReady) return;
    final Size screenSize = MediaQuery.sizeOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    capturing = true;
    HapticService.impact();
    setState(() {
      locked = true;
      liveAura = 1.0;
    });

    String? cardPath;
    try {
      await stopReading();
      final ScannerShot? shot = await takeAlignedShot(
        screenSize: screenSize,
        bleedFraction: 0.02,
        tempPrefix: _side == _Side.front ? 'card_front' : 'card_back',
      );
      if (shot == null) return;
      cardPath = shot.path;
      await _completeCapturedSide(
        cardPath: shot.path,
        previewImage: shot.image ?? await decodeScanFile(shot.path),
        reduceMotion: reduceMotion,
      );
      cardPath = null;
    } catch (_) {
      await deleteScanFile(cardPath);
      if (mounted) failScan('The photo did not take. Try again.');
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
    try {
      tempCopy = await pickPhotoCopy(
        _side == _Side.front ? 'card_front_pick' : 'card_back_pick',
      );
      if (tempCopy == null) return;
      final ui.Image previewImage = await decodeScanFile(tempCopy);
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

  /// Runs OCR in parallel with the split-second prismatic bloom over the card
  /// window, then transitions seamlessly to the back side (front) or opens the
  /// cinematic portal morph into [CardReviewScreen] (back).
  Future<void> _completeCapturedSide({
    required String cardPath,
    required ui.Image previewImage,
    required bool reduceMotion,
  }) async {
    final bool isFront = _side == _Side.front;
    final Future<CardScanFields> ocrFuture = CardScanService.readFile(cardPath);

    if (reduceMotion) {
      previewImage.dispose();
    } else {
      // Split-second surge: prismatic gradient floods and covers the card.
      await playBloom(
        previewImage,
        peak: 0.46,
        duration: const Duration(milliseconds: 300),
        flips: isFront,
      );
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
        locked = false;
        liveAura = 0.0;
      });

      if (!reduceMotion) {
        await moveBloom(1.0, const Duration(milliseconds: 380));
      }
      if (!mounted) return;
      resetBloom();
      await startReading();
    } else {
      final String? previous = _backPath;
      _backPath = cardPath;
      _backFields = fields;
      await deleteScanFile(previous);
      if (!mounted) return;

      if (!reduceMotion) {
        // Hold peak luminous sheen briefly before morphing into review.
        await moveBloom(
          0.56,
          const Duration(milliseconds: 110),
          curve: Curves.easeOut,
        );
      }
      if (!mounted) return;
      await _openReview();
    }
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
    resetBloom();
    try {
      await camera?.resumePreview();
    } catch (_) {}
    if (mounted && phase == ScanPhase.scanning) {
      setState(() {
        locked = false;
        liveAura = 0.0;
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
    resetBloom();
    setState(() {
      _side = _Side.front;
      locked = false;
      liveAura = 0.0;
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
    final bool front = _side == _Side.front;
    return buildViewfinder(
      title: front ? 'Scan your card' : 'Flip your card',
      subtitle: front
          ? 'Position the front inside the frame.'
          : 'Show the back to read the remaining details.',
      status: capturing
          ? (front ? 'Captured front' : 'Reading details…')
          : locked
          ? 'Hold still'
          : front
          ? 'Reads automatically when steady'
          : 'Turn the card over in the frame',
      statusLocked: locked || capturing,
      backIcon: front ? CupertinoIcons.xmark : CupertinoIcons.chevron_back,
      onBack: _back,
      onCapture: _capture,
      onPickMedia: _pickFromGallery,
      secondaryLabel: front ? 'Type it instead' : 'This side is blank',
      onSecondaryTap: _typeInstead,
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
      final ui.Image decoded = await decodeScanFile(widget.imagePath);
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
