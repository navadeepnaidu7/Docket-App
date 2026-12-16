import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/motion/smooth_curves.dart';
import '../../../core/theme/app_theme.dart';
import '../scanner/scanner_chrome.dart';
import '../scanner_capture_button.dart';
import 'scan_morph_shaders.dart';

/// Lifecycle phase of [ScanMorphStage].
enum ScanMorphPhase {
  /// Camera/upload preview with corner brackets and shutter button.
  viewfinder,

  /// Brief shutter flash while viewfinder chrome fades out.
  flash,

  /// Isolated document on black with iridescent scan sweep + field lock-ins.
  scanning,

  /// Dual-texture radial chromatic portal expanding into the destination UI.
  morphing,

  /// Live destination widget exposed; attachment pill & CTA settle into place.
  settled,
}

/// Imperative handle for driving [ScanMorphStage] from a scanner, upload
/// controller, or standalone preview harness.
class ScanMorphController extends ChangeNotifier {
  ScanMorphPhase _phase = ScanMorphPhase.viewfinder;
  bool _extractionReady = true;
  bool _markedReadyExplicitly = false;
  double? _scrubProgress;
  int _runVersion = 0;

  ScanMorphPhase get phase => _phase;
  bool get extractionReady => _extractionReady;
  double? get scrubProgress => _scrubProgress;
  int get runVersion => _runVersion;

  VoidCallback? _onTriggerCapture;
  VoidCallback? _onExtractionReady;
  void Function({bool autoCapture})? _onReset;
  VoidCallback? _onReplayFromCapture;
  ValueChanged<double?>? _onScrubChanged;

  void _attach({
    required VoidCallback onTriggerCapture,
    required VoidCallback onExtractionReady,
    required void Function({bool autoCapture}) onReset,
    required VoidCallback onReplayFromCapture,
    required ValueChanged<double?> onScrubChanged,
  }) {
    _onTriggerCapture = onTriggerCapture;
    _onExtractionReady = onExtractionReady;
    _onReset = onReset;
    _onReplayFromCapture = onReplayFromCapture;
    _onScrubChanged = onScrubChanged;
  }

  void _detach() {
    _onTriggerCapture = null;
    _onExtractionReady = null;
    _onReset = null;
    _onReplayFromCapture = null;
    _onScrubChanged = null;
  }

  void _setPhase(ScanMorphPhase next) {
    if (_phase == next) return;
    _phase = next;
    notifyListeners();
  }

  /// Starts the shutter flash -> scan sweep -> portal morph sequence.
  void triggerCapture({bool waitForExternalReady = false}) {
    _scrubProgress = null;
    _markedReadyExplicitly = false;
    _extractionReady = !waitForExternalReady;
    _runVersion++;
    _onTriggerCapture?.call();
    notifyListeners();
  }

  /// Signals that async OCR or server pass extraction has finished so the
  /// looping scan beam can lock in and open the portal.
  void markExtractionReady() {
    _markedReadyExplicitly = true;
    if (_extractionReady) return;
    _extractionReady = true;
    _onExtractionReady?.call();
    notifyListeners();
  }

  /// Returns to the viewfinder state (e.g. "Retake").
  void resetToViewfinder({bool autoCapture = false}) {
    _scrubProgress = null;
    _markedReadyExplicitly = false;
    _extractionReady = true;
    _runVersion++;
    _onReset?.call(autoCapture: autoCapture);
    notifyListeners();
  }

  /// Replays immediately from the shutter flash without pausing on viewfinder.
  void replayFromCapture({bool waitForExternalReady = false}) {
    _scrubProgress = null;
    _markedReadyExplicitly = false;
    _extractionReady = !waitForExternalReady;
    _runVersion++;
    _onReplayFromCapture?.call();
    notifyListeners();
  }

  /// Freezes the stage at a normalized `[0.0, 1.0]` timeline position, or
  /// resumes live playback when passed `null`.
  void setScrub(double? progress) {
    final double? clamped = progress?.clamp(0.0, 1.0);
    if (_scrubProgress == clamped) return;
    _scrubProgress = clamped;
    _onScrubChanged?.call(clamped);
    notifyListeners();
  }
}

/// Reusable scan-sweep and radial chromatic portal morph stage.
///
/// Renders [sourceDocument] (or an existing [sourceImage]) isolated on a dark
/// stage, sweeps an iridescent GLSL scan beam that lifts document contrast and
/// locks detected [highlightBoxes], then captures a one-shot snapshot of
/// [destinationBuilder] and opens a dual-sampler chromatic shockwave straight
/// into the live destination widget.
class ScanMorphStage extends StatefulWidget {
  const ScanMorphStage({
    super.key,
    required this.controller,
    required this.sourceDocument,
    required this.destinationBuilder,
    required this.documentAspectRatio,
    this.sourceImage,
    this.documentWidthFactor = 0.72,
    this.documentCornerRadius = 12,
    this.highlightBoxes = const <Rect>[],
    this.viewfinderTitle = 'Scan document',
    this.viewfinderBadge = 'Document detected',
    this.scanningStatusText,
    this.destinationBrightness = Brightness.dark,
    this.scanDuration = const Duration(milliseconds: 1650),
    this.morphDuration = const Duration(milliseconds: 960),
    this.timeScale = 1.0,
    this.waitForExternalReady = false,
    this.startImmediately = false,
    this.autoCaptureDelay,
    this.showViewfinderTopBar = true,
    this.viewfinderLeadingControl,
    this.onClose,
    this.onSettled,
  });

  final ScanMorphController controller;

  /// Widget painted inside the viewfinder and snapshotted once for the scan
  /// shader when [sourceImage] is not supplied.
  final Widget sourceDocument;

  /// Optional pre-decoded raster image (e.g. camera still or rasterized PDF).
  final ui.Image? sourceImage;

  /// Destination screen/card revealed through the portal.
  ///
  /// [settleProgress] stays `0.0` during the morph snapshot and animates to
  /// `1.0` once the live destination is exposed, letting attachment rows slide
  /// in and the primary CTA activate cleanly after handoff.
  final Widget Function(BuildContext context, double settleProgress)
      destinationBuilder;

  final double documentAspectRatio;
  final double documentWidthFactor;
  final double documentCornerRadius;

  /// Normalized `0..1` bounding boxes inside the document for OCR lock pills.
  final List<Rect> highlightBoxes;

  final String viewfinderTitle;
  final String viewfinderBadge;
  final String? scanningStatusText;
  final Brightness destinationBrightness;
  final Duration scanDuration;
  final Duration morphDuration;

  /// Slow-motion or speed multiplier (`1.0` normal, `0.35` slow-mo).
  final double timeScale;

  /// When true, the scan beam loops gently after its first pass until
  /// [ScanMorphController.markExtractionReady] is called.
  final bool waitForExternalReady;

  /// When true, skips the viewfinder chrome and begins directly with the
  /// isolated scan sweep (ideal after crop confirmation or file upload).
  final bool startImmediately;

  /// Optional delay before automatically firing capture from the viewfinder.
  final Duration? autoCaptureDelay;

  final bool showViewfinderTopBar;

  /// Optional bottom-left control opposite the "Auto" badge on the viewfinder
  /// (e.g. pick a real photo/card to align).
  final Widget? viewfinderLeadingControl;
  final VoidCallback? onClose;
  final VoidCallback? onSettled;

  @override
  State<ScanMorphStage> createState() => _ScanMorphStageState();
}

class _ScanMorphStageState extends State<ScanMorphStage>
    with TickerProviderStateMixin {
  final GlobalKey _sourceKey = GlobalKey();
  final GlobalKey _beforeKey = GlobalKey();
  final GlobalKey _afterKey = GlobalKey();

  late final AnimationController _flashCtrl;
  late final AnimationController _scanCtrl;
  late final AnimationController _ambientLoopCtrl;
  late final AnimationController _morphCtrl;
  late final AnimationController _settleCtrl;
  late final AnimationController _clockCtrl;

  ui.FragmentShader? _scanShader;
  ui.FragmentShader? _portalShader;
  bool _fboFlipY = false;
  bool _decodedFlipY = false;

  ui.Image? _ownedSourceImage;
  ui.Image? _beforeSnapshot;
  ui.Image? _afterSnapshot;

  Timer? _autoTimer;
  Timer? _lockInTimer;

  ScanMorphPhase _phase = ScanMorphPhase.viewfinder;
  bool _loopingForAsync = false;
  bool _capturingMorphFrames = false;
  int _generation = 0;
  Size _lastStageSize = Size.zero;

  static const Curve _portalCurve = Cubic(0.32, 0.02, 0.24, 1.0);
  static const Duration _flashBase = Duration(milliseconds: 230);
  static const Duration _lockHoldBase = Duration(milliseconds: 240);
  static const Duration _settleBase = Duration(milliseconds: 380);
  static const Duration _ambientLoopBase = Duration(milliseconds: 1650);

  Duration _scaled(Duration base) {
    final double factor = widget.timeScale.clamp(0.15, 3.0);
    return Duration(
      milliseconds: math.max(16, (base.inMilliseconds / factor).round()),
    );
  }

  ui.Image? get _activeSourceImage => widget.sourceImage ?? _ownedSourceImage;

  @override
  void initState() {
    super.initState();
    _flashCtrl = AnimationController(vsync: this, duration: _scaled(_flashBase));
    _scanCtrl = AnimationController(
      vsync: this,
      duration: _scaled(widget.scanDuration),
    );
    _ambientLoopCtrl = AnimationController(
      vsync: this,
      duration: _scaled(_ambientLoopBase),
    );
    _morphCtrl = AnimationController(
      vsync: this,
      duration: _scaled(widget.morphDuration),
    );
    _settleCtrl = AnimationController(
      vsync: this,
      duration: _scaled(_settleBase),
    );
    _clockCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );

    widget.controller._attach(
      onTriggerCapture: _handleTriggerCapture,
      onExtractionReady: _handleExtractionReady,
      onReset: _handleReset,
      onReplayFromCapture: _handleReplayFromCapture,
      onScrubChanged: _handleScrubChanged,
    );

    unawaited(_initShaders());
    if (widget.startImmediately) {
      _phase = ScanMorphPhase.scanning;
      if (widget.waitForExternalReady &&
          !widget.controller._markedReadyExplicitly) {
        widget.controller._extractionReady = false;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.controller._setPhase(ScanMorphPhase.scanning);
        unawaited(_runScanFromIsolated(_generation));
      });
    } else {
      _scheduleAutoCaptureIfNeeded();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool shouldTick = !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (shouldTick && !_clockCtrl.isAnimating) {
      _clockCtrl.repeat();
    } else if (!shouldTick && _clockCtrl.isAnimating) {
      _clockCtrl.stop();
    }
  }

  Future<void> _initShaders() async {
    final bundle = await ScanMorphShaders.warmUp();
    if (!mounted || bundle == null) return;
    setState(() {
      _scanShader = bundle.scanBeam.fragmentShader();
      _portalShader = bundle.portalMorph.fragmentShader();
      _fboFlipY = bundle.fboSamplerFlipY;
      _decodedFlipY = bundle.decodedSamplerFlipY;
    });
  }

  @override
  void didUpdateWidget(covariant ScanMorphStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._detach();
      widget.controller._attach(
        onTriggerCapture: _handleTriggerCapture,
        onExtractionReady: _handleExtractionReady,
        onReset: _handleReset,
        onReplayFromCapture: _handleReplayFromCapture,
        onScrubChanged: _handleScrubChanged,
      );
    }
    if (oldWidget.scanDuration != widget.scanDuration ||
        oldWidget.timeScale != widget.timeScale) {
      _scanCtrl.duration = _scaled(widget.scanDuration);
      _flashCtrl.duration = _scaled(_flashBase);
      _ambientLoopCtrl.duration = _scaled(_ambientLoopBase);
      _settleCtrl.duration = _scaled(_settleBase);
    }
    if (oldWidget.morphDuration != widget.morphDuration ||
        oldWidget.timeScale != widget.timeScale) {
      _morphCtrl.duration = _scaled(widget.morphDuration);
    }
    if (oldWidget.destinationBrightness != widget.destinationBrightness ||
        oldWidget.documentAspectRatio != widget.documentAspectRatio ||
        oldWidget.sourceImage != widget.sourceImage) {
      _disposeSnapshots();
    }
  }

  @override
  void dispose() {
    widget.controller._detach();
    _cancelTimers();
    _disposeSnapshots();
    _scanShader?.dispose();
    _portalShader?.dispose();
    _flashCtrl.dispose();
    _scanCtrl.dispose();
    _ambientLoopCtrl.dispose();
    _morphCtrl.dispose();
    _settleCtrl.dispose();
    _clockCtrl.dispose();
    super.dispose();
  }

  void _cancelTimers() {
    _autoTimer?.cancel();
    _autoTimer = null;
    _lockInTimer?.cancel();
    _lockInTimer = null;
  }

  void _disposeSnapshots({bool keepSource = false}) {
    if (!keepSource) {
      _ownedSourceImage?.dispose();
      _ownedSourceImage = null;
    }
    _beforeSnapshot?.dispose();
    _beforeSnapshot = null;
    _afterSnapshot?.dispose();
    _afterSnapshot = null;
  }

  void _setPhase(ScanMorphPhase next) {
    if (!mounted) return;
    setState(() => _phase = next);
    widget.controller._setPhase(next);
  }

  void _scheduleAutoCaptureIfNeeded() {
    _autoTimer?.cancel();
    final Duration? delay = widget.autoCaptureDelay;
    if (delay == null || widget.controller.scrubProgress != null) return;
    _autoTimer = Timer(delay, () {
      if (!mounted || _phase != ScanMorphPhase.viewfinder) return;
      widget.controller.triggerCapture(
        waitForExternalReady: widget.waitForExternalReady,
      );
    });
  }

  void _handleReset({bool autoCapture = false}) {
    _generation++;
    _cancelTimers();
    _stopAllAnimations();
    _loopingForAsync = false;
    _capturingMorphFrames = false;
    _disposeSnapshots();
    _setPhase(ScanMorphPhase.viewfinder);
    if (autoCapture) {
      _scheduleAutoCaptureIfNeeded();
    }
  }

  void _handleReplayFromCapture() {
    _generation++;
    _cancelTimers();
    _stopAllAnimations();
    _loopingForAsync = false;
    _capturingMorphFrames = false;
    _disposeSnapshots();
    _setPhase(ScanMorphPhase.viewfinder);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_runCaptureSequence(_generation));
    });
  }

  void _handleTriggerCapture() {
    _generation++;
    _cancelTimers();
    unawaited(_runCaptureSequence(_generation));
  }

  void _handleExtractionReady() {
    if (!_loopingForAsync || _phase != ScanMorphPhase.scanning) return;
    _loopingForAsync = false;
    _ambientLoopCtrl.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _setPhase(ScanMorphPhase.settled);
      _settleCtrl.value = 1.0;
      widget.onSettled?.call();
      return;
    }
    unawaited(_finishScanAndMorph(_generation));
  }

  void _handleScrubChanged(double? progress) {
    if (progress == null) {
      setState(() {});
      return;
    }
    _cancelTimers();
    _stopAllAnimations();
    _loopingForAsync = false;
    if (_activeSourceImage == null ||
        _beforeSnapshot == null ||
        _afterSnapshot == null) {
      unawaited(_prepareScrubSnapshots(_generation));
    }
    setState(() {});
  }

  void _stopAllAnimations() {
    _flashCtrl.stop();
    _scanCtrl.stop();
    _ambientLoopCtrl.stop();
    _morphCtrl.stop();
    _settleCtrl.stop();
    _flashCtrl.value = 0;
    _scanCtrl.value = 0;
    _ambientLoopCtrl.value = 0;
    _morphCtrl.value = 0;
    _settleCtrl.value = 0;
  }

  Future<ui.Image?> _captureBoundary(GlobalKey key) async {
    final BuildContext? ctx = key.currentContext;
    if (ctx == null) return null;
    final RenderObject? ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) {
      return null;
    }
    final double dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    try {
      return await ro.toImage(pixelRatio: dpr);
    } catch (_) {
      return null;
    }
  }

  Future<void> _prepareScrubSnapshots(int gen) async {
    if (_capturingMorphFrames) return;
    _capturingMorphFrames = true;
    try {
      if (_activeSourceImage == null) {
        final ui.Image? src = await _captureBoundary(_sourceKey);
        if (!mounted || gen != _generation) {
          src?.dispose();
          return;
        }
        _ownedSourceImage?.dispose();
        _ownedSourceImage = src;
      }
      if (_beforeSnapshot == null || _afterSnapshot == null) {
        // Ensure a frame paints with the enhanced scan before capturing _beforeKey.
        if (mounted) setState(() {});
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _generation) return;
        final ui.Image? before = await _captureBoundary(_beforeKey);
        final ui.Image? after = await _captureBoundary(_afterKey);
        if (!mounted || gen != _generation) {
          before?.dispose();
          after?.dispose();
          return;
        }
        _beforeSnapshot?.dispose();
        _afterSnapshot?.dispose();
        _beforeSnapshot = before;
        _afterSnapshot = after;
      }
      if (mounted) setState(() {});
    } finally {
      _capturingMorphFrames = false;
    }
  }

  Future<void> _runScanFromIsolated(int gen) async {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      if (!widget.controller.extractionReady) {
        setState(() => _loopingForAsync = true);
        return;
      }
      _setPhase(ScanMorphPhase.settled);
      _settleCtrl.value = 1.0;
      widget.onSettled?.call();
      return;
    }

    // Ensure shaders are warm and capture _sourceKey if sourceImage wasn't given.
    if (_scanShader == null) {
      await _initShaders();
      if (!mounted || gen != _generation) return;
    }
    if (widget.sourceImage == null && _ownedSourceImage == null) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _generation) return;
      final ui.Image? captured = await _captureBoundary(_sourceKey);
      if (!mounted || gen != _generation) {
        captured?.dispose();
        return;
      }
      _ownedSourceImage = captured;
    }

    _setPhase(ScanMorphPhase.scanning);
    _scanCtrl.duration = _scaled(widget.scanDuration);
    await _scanCtrl.forward(from: 0);
    if (!mounted || gen != _generation) return;

    if (!widget.controller.extractionReady) {
      setState(() => _loopingForAsync = true);
      _ambientLoopCtrl.duration = _scaled(_ambientLoopBase);
      _ambientLoopCtrl.repeat(reverse: true);
      return;
    }

    await _finishScanAndMorph(gen);
  }

  Future<void> _runCaptureSequence(int gen) async {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    HapticService.impact();

    if (reduceMotion) {
      if (!widget.controller.extractionReady) {
        _setPhase(ScanMorphPhase.scanning);
        setState(() => _loopingForAsync = true);
        return;
      }
      _setPhase(ScanMorphPhase.settled);
      _settleCtrl.value = 1.0;
      widget.onSettled?.call();
      return;
    }

    // 1. Capture the source document widget into a GPU image while viewfinder is live.
    if (widget.sourceImage == null && _ownedSourceImage == null) {
      final ui.Image? captured = await _captureBoundary(_sourceKey);
      if (!mounted || gen != _generation) {
        captured?.dispose();
        return;
      }
      _ownedSourceImage = captured;
    }

    // 2. Shutter flash beat.
    _setPhase(ScanMorphPhase.flash);
    _flashCtrl.duration = _scaled(_flashBase);
    await _flashCtrl.forward(from: 0);
    if (!mounted || gen != _generation) return;

    // 3. Iridescent scan sweep across the isolated document.
    _setPhase(ScanMorphPhase.scanning);
    _scanCtrl.duration = _scaled(widget.scanDuration);
    await _scanCtrl.forward(from: 0);
    if (!mounted || gen != _generation) return;

    // If waiting on server extraction (e.g. Pass PDF upload), loop gently.
    if (!widget.controller.extractionReady) {
      setState(() => _loopingForAsync = true);
      _ambientLoopCtrl.duration = _scaled(_ambientLoopBase);
      _ambientLoopCtrl.repeat(reverse: true);
      return;
    }

    await _finishScanAndMorph(gen);
  }

  Future<void> _finishScanAndMorph(int gen) async {
    if (_capturingMorphFrames) return;
    _capturingMorphFrames = true;
    try {
      // Brief lock-in beat so the enhanced document + locked field pills breathe
      // while we capture both offscreen textures with zero frame hitch.
      final Future<void> lockHold = Future<void>.delayed(_scaled(_lockHoldBase));

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _generation) return;

      final List<ui.Image?> snaps = await Future.wait<ui.Image?>(<Future<ui.Image?>>[
        _captureBoundary(_beforeKey),
        _captureBoundary(_afterKey),
      ]);
      await lockHold;

      if (!mounted || gen != _generation) {
        snaps[0]?.dispose();
        snaps[1]?.dispose();
        return;
      }

      _beforeSnapshot?.dispose();
      _afterSnapshot?.dispose();
      _beforeSnapshot = snaps[0];
      _afterSnapshot = snaps[1];
    } finally {
      _capturingMorphFrames = false;
    }

    if (!mounted || gen != _generation) return;

    // 4. Radial chromatic portal morph.
    HapticService.select();
    _setPhase(ScanMorphPhase.morphing);
    _morphCtrl.duration = _scaled(widget.morphDuration);
    await _morphCtrl.forward(from: 0);
    if (!mounted || gen != _generation) return;

    // 5. Handoff to the live destination widget + final settle beat.
    HapticService.success();
    _setPhase(ScanMorphPhase.settled);
    _settleCtrl.duration = _scaled(_settleBase);
    await _settleCtrl.forward(from: 0);
    if (!mounted || gen != _generation) return;
    widget.onSettled?.call();
  }

  Rect _computeDocRect(Size stageSize) {
    final double maxW = stageSize.width * widget.documentWidthFactor;
    final double maxH = stageSize.height * 0.56;
    double w = maxW;
    double h = w / widget.documentAspectRatio;
    if (h > maxH) {
      h = maxH;
      w = h * widget.documentAspectRatio;
    }
    final double left = (stageSize.width - w) * 0.5;
    final double top = (stageSize.height - h) * 0.47;
    return Rect.fromLTWH(left, top, w, h);
  }

  _EffectiveFrame _resolveEffectiveFrame() {
    final double? scrub = widget.controller.scrubProgress;
    if (scrub == null) {
      return _EffectiveFrame(
        phase: _phase,
        flashT: _flashCtrl.value,
        scanT: _scanCtrl.value,
        looping: _loopingForAsync,
        loopT: _ambientLoopCtrl.value,
        morphT: _morphCtrl.value,
        settleT: _settleCtrl.value,
      );
    }

    // Unified 0..1 scrub timeline so any frame of the transition can be frozen.
    if (scrub < 0.08) {
      return _EffectiveFrame(
        phase: ScanMorphPhase.flash,
        flashT: scrub / 0.08,
        scanT: 0,
        looping: false,
        loopT: 0,
        morphT: 0,
        settleT: 0,
      );
    }
    if (scrub < 0.58) {
      final double scanNorm = ((scrub - 0.08) / 0.44).clamp(0.0, 1.0);
      return _EffectiveFrame(
        phase: ScanMorphPhase.scanning,
        flashT: 1,
        scanT: scanNorm,
        looping: false,
        loopT: 0,
        morphT: 0,
        settleT: 0,
      );
    }
    if (scrub < 0.90) {
      final double morphNorm = ((scrub - 0.58) / 0.32).clamp(0.0, 1.0);
      return _EffectiveFrame(
        phase: ScanMorphPhase.morphing,
        flashT: 1,
        scanT: 1,
        looping: false,
        loopT: 0,
        morphT: morphNorm,
        settleT: 0,
      );
    }
    final double settleNorm = ((scrub - 0.90) / 0.10).clamp(0.0, 1.0);
    return _EffectiveFrame(
      phase: ScanMorphPhase.settled,
      flashT: 1,
      scanT: 1,
      looping: false,
      loopT: 0,
      morphT: 1,
      settleT: settleNorm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Listenable repaintSignal = Listenable.merge(<Listenable>[
      _flashCtrl,
      _scanCtrl,
      _ambientLoopCtrl,
      _morphCtrl,
      _settleCtrl,
      _clockCtrl,
      widget.controller,
    ]);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size stageSize = constraints.biggest;
        if (_lastStageSize != Size.zero && _lastStageSize != stageSize) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _disposeSnapshots();
          });
        }
        _lastStageSize = stageSize;

        final Rect docRect = _computeDocRect(stageSize);
        final Offset origin = Offset(
          (docRect.center.dx / math.max(1, stageSize.width)).clamp(0.1, 0.9),
          (docRect.center.dy / math.max(1, stageSize.height)).clamp(0.1, 0.9),
        );

        return AnimatedBuilder(
          animation: repaintSignal,
          builder: (BuildContext context, Widget? _) {
            final _EffectiveFrame frame = _resolveEffectiveFrame();
            final double clockSeconds = _clockCtrl.value * 60.0;
            final bool isSettled = frame.phase == ScanMorphPhase.settled;
            final bool showMorph = frame.phase == ScanMorphPhase.morphing;
            final bool showBeforeStage = !isSettled && !showMorph;
            final double settleProgress = isSettled
                ? strongEaseOut.transform(frame.settleT)
                : 0.0;

            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                // Layer 0: Real destination screen/card. Kept mounted behind the
                // opaque dark stage at full opacity so RepaintBoundary.toImage()
                // captures a pixel-perfect snapshot with zero blink on handoff.
                IgnorePointer(
                  ignoring: !isSettled,
                  child: ExcludeSemantics(
                    excluding: !isSettled,
                    child: RepaintBoundary(
                      key: _afterKey,
                      child: widget.destinationBuilder(context, settleProgress),
                    ),
                  ),
                ),

                // Layer 1: Opaque dark scan stage (viewfinder, flash, or scan beam).
                if (showBeforeStage || _capturingMorphFrames)
                  RepaintBoundary(
                    key: _beforeKey,
                    child: _buildBeforeStage(
                      context: context,
                      stageSize: stageSize,
                      docRect: docRect,
                      frame: frame,
                      clockSeconds: clockSeconds,
                    ),
                  ),

                // Layer 2: Dual-sampler GLSL radial chromatic portal morph.
                if (showMorph)
                  _buildMorphLayer(
                    stageSize: stageSize,
                    origin: origin,
                    morphT: frame.morphT,
                    clockSeconds: clockSeconds,
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildBeforeStage({
    required BuildContext context,
    required Size stageSize,
    required Rect docRect,
    required _EffectiveFrame frame,
    required double clockSeconds,
  }) {
    final bool capturingLockedScan =
        _capturingMorphFrames && _activeSourceImage != null;
    final bool isScanning =
        frame.phase == ScanMorphPhase.scanning || capturingLockedScan;
    final bool isFlash = !capturingLockedScan && frame.phase == ScanMorphPhase.flash;
    final bool isViewfinder =
        !capturingLockedScan && frame.phase == ScanMorphPhase.viewfinder;
    final double effectiveScanT = capturingLockedScan ? 1.0 : frame.scanT;
    final bool effectiveLooping = capturingLockedScan ? false : frame.looping;

    // Shutter flash curve: sharp white peak then rapid release.
    final double flashAlpha = isFlash
        ? math.sin(frame.flashT * math.pi) * 0.86
        : 0.0;

    // Chrome fades out cleanly during flash.
    final double chromeOpacity = isViewfinder
        ? 1.0
        : isFlash
            ? (1.0 - Curves.easeOutCubic.transform(frame.flashT))
            : 0.0;

    // Subtle lift/settle right after capture.
    final double docScale = isViewfinder
        ? 1.0
        : isFlash
            ? ui.lerpDouble(1.0, 1.018, Curves.easeOut.transform(frame.flashT))!
            : 1.018;

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Subtle ambient viewfinder backdrop before capture.
          if (chromeOpacity > 0.01)
            Opacity(
              opacity: chromeOpacity,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -0.05),
                    radius: 1.05,
                    colors: <Color>[
                      Color(0xFF1D1E22),
                      Color(0xFF0A0A0C),
                      Color(0xFF000000),
                    ],
                  ),
                ),
              ),
            ),

          // Isolated source document mounted for viewfinder & snapshot capture.
          // Keep ColorFiltered and ClipRRect OUTSIDE _sourceKey so the GPU
          // snapshot stays full-bright and un-clipped for the scan shader.
          if (!isScanning || _scanShader == null || _activeSourceImage == null)
            Positioned.fromRect(
              rect: docRect,
              child: Transform.scale(
                scale: docScale,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    widget.documentCornerRadius,
                  ),
                  child: ColorFiltered(
                    colorFilter: isViewfinder
                        ? const ColorFilter.matrix(<double>[
                            0.82, 0, 0, 0, 0,
                            0, 0.81, 0, 0, 0,
                            0, 0, 0.79, 0, 0,
                            0, 0, 0, 1, 0,
                          ])
                        : const ColorFilter.mode(
                            Colors.transparent,
                            BlendMode.dst,
                          ),
                    child: RepaintBoundary(
                      key: _sourceKey,
                      child: widget.sourceDocument,
                    ),
                  ),
                ),
              ),
            ),

          // Stage 2 GLSL iridescent scan beam + optical lift + OCR field pills.
          if (isScanning && _scanShader != null && _activeSourceImage != null)
            CustomPaint(
              painter: _ScanBeamPainter(
                shader: _scanShader!,
                sourceImage: _activeSourceImage!,
                docRect: _scaledRect(docRect, docScale),
                cornerRadius: widget.documentCornerRadius * docScale,
                scanT: effectiveScanT,
                looping: effectiveLooping,
                loopT: frame.loopT,
                clockSeconds: clockSeconds,
                highlightBoxes: widget.highlightBoxes,
                flipY: widget.sourceImage != null ? _decodedFlipY : _fboFlipY,
              ),
              child: const SizedBox.expand(),
            ),

          // Non-shader fallback beam for widget tests / unsupported GPUs.
          if (isScanning && (_scanShader == null || _activeSourceImage == null))
            CustomPaint(
              painter: _FallbackScanBeamPainter(
                docRect: _scaledRect(docRect, docScale),
                scanT: effectiveLooping ? frame.loopT : effectiveScanT,
              ),
              child: const SizedBox.expand(),
            ),

          // Viewfinder corner brackets & header/shutter chrome.
          if (chromeOpacity > 0.01)
            Opacity(
              opacity: chromeOpacity,
              child: _buildViewfinderChrome(context, docRect),
            ),

          // Quiet status caption below the document during scan & async extraction.
          if (isScanning &&
              !capturingLockedScan &&
              widget.scanningStatusText != null &&
              widget.scanningStatusText!.isNotEmpty)
            Positioned(
              left: 24,
              right: 24,
              top: docRect.bottom + 28,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Container(
                    key: ValueKey<String>(widget.scanningStatusText!),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      widget.scanningStatusText!,
                      style: AppFonts.ui(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.86),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Camera shutter flash.
          if (flashAlpha > 0.005)
            IgnorePointer(
              child: ColoredBox(
                color: Colors.white.withValues(alpha: flashAlpha),
              ),
            ),
        ],
      ),
    );
  }

  Rect _scaledRect(Rect rect, double scale) {
    final double w = rect.width * scale;
    final double h = rect.height * scale;
    return Rect.fromCenter(center: rect.center, width: w, height: h);
  }

  Widget _buildViewfinderChrome(BuildContext context, Rect docRect) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // Dark borderless scrim framing the document window (no harsh borders).
        IgnorePointer(
          child: CustomPaint(
            painter: _ViewfinderBorderlessScrimPainter(
              rect: docRect,
              radius: widget.documentCornerRadius,
            ),
          ),
        ),

        // Top bar + detected badge (aligned topCenter so pan/pinch inside
        // docRect is never blocked by the header).
        if (widget.showViewfinderTopBar)
          Align(
            alignment: Alignment.topCenter,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        ScannerGlassButton(
                          icon: Icons.close_rounded,
                          onTap: widget.onClose ?? () {},
                        ),
                        Expanded(
                          child: Center(
                            child: Text(
                              widget.viewfinderTitle,
                              style: AppFonts.ui(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 44),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: AppTheme.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          widget.viewfinderBadge,
                          style: AppFonts.ui(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

        // Bottom shutter control bar.
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  SizedBox(
                    width: 68,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: widget.viewfinderLeadingControl ??
                          const SizedBox.shrink(),
                    ),
                  ),
                  ScannerCaptureButton(
                    onTap: () => widget.controller.triggerCapture(
                      waitForExternalReady: widget.waitForExternalReady,
                    ),
                  ),
                  Container(
                    width: 68,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      'Auto',
                      style: AppFonts.ui(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMorphLayer({
    required Size stageSize,
    required Offset origin,
    required double morphT,
    required double clockSeconds,
  }) {
    final double curvedT = _portalCurve.transform(morphT.clamp(0.0, 1.0));
    final ui.FragmentShader? shader = _portalShader;
    final ui.Image? before = _beforeSnapshot;
    final ui.Image? after = _afterSnapshot;

    if (shader != null && before != null && after != null) {
      return IgnorePointer(
        child: CustomPaint(
          painter: _PortalMorphPainter(
            shader: shader,
            beforeImage: before,
            afterImage: after,
            morphT: curvedT,
            clockSeconds: clockSeconds,
            isDarkDest: widget.destinationBrightness == Brightness.dark,
            origin: origin,
            flipBeforeY: _fboFlipY,
            flipAfterY: _fboFlipY,
          ),
          child: const SizedBox.expand(),
        ),
      );
    }

    // Fallback crossfade when snapshots or shaders are unavailable.
    return IgnorePointer(
      child: Opacity(
        opacity: (1.0 - curvedT).clamp(0.0, 1.0),
        child: const ColoredBox(color: Colors.black),
      ),
    );
  }
}

class _EffectiveFrame {
  const _EffectiveFrame({
    required this.phase,
    required this.flashT,
    required this.scanT,
    required this.looping,
    required this.loopT,
    required this.morphT,
    required this.settleT,
  });

  final ScanMorphPhase phase;
  final double flashT;
  final double scanT;
  final bool looping;
  final double loopT;
  final double morphT;
  final double settleT;
}

class _ScanBeamPainter extends CustomPainter {
  const _ScanBeamPainter({
    required this.shader,
    required this.sourceImage,
    required this.docRect,
    required this.cornerRadius,
    required this.scanT,
    required this.looping,
    required this.loopT,
    required this.clockSeconds,
    required this.highlightBoxes,
    required this.flipY,
  });

  final ui.FragmentShader shader;
  final ui.Image sourceImage;
  final Rect docRect;
  final double cornerRadius;
  final double scanT;
  final bool looping;
  final double loopT;
  final double clockSeconds;
  final List<Rect> highlightBoxes;
  final bool flipY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final double sweepCurve = Curves.easeInOutSine.transform(
      scanT.clamp(0.0, 1.0),
    );
    final double scanY;
    final double beamIntensity;
    if (looping) {
      // Calm secondary pass while awaiting server pass extraction.
      final double pingPong = Curves.easeInOutSine.transform(loopT);
      scanY = ui.lerpDouble(1.08, -0.08, pingPong)!;
      beamIntensity = 0.62;
    } else {
      scanY = ui.lerpDouble(-0.22, 1.24, sweepCurve)!;
      final double fadeIn = (scanT / 0.12).clamp(0.0, 1.0);
      final double fadeOut = 1.0 - ((scanT - 0.84) / 0.16).clamp(0.0, 1.0) * 0.68;
      beamIntensity = fadeIn * fadeOut;
    }

    final int boxCount = math.min(6, highlightBoxes.length);

    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, docRect.left)
      ..setFloat(3, docRect.top)
      ..setFloat(4, docRect.width)
      ..setFloat(5, docRect.height)
      ..setFloat(6, cornerRadius)
      ..setFloat(7, scanY)
      ..setFloat(8, clockSeconds)
      ..setFloat(9, beamIntensity)
      ..setFloat(10, looping ? 2.0 : 1.0) // uEnhance (2.0 keeps sweep locked)
      ..setFloat(11, boxCount.toDouble());

    for (int i = 0; i < 6; i++) {
      final int base = 12 + i * 4;
      if (i < boxCount) {
        final Rect b = highlightBoxes[i];
        shader
          ..setFloat(base, b.left)
          ..setFloat(base + 1, b.top)
          ..setFloat(base + 2, b.right)
          ..setFloat(base + 3, b.bottom);
      } else {
        shader
          ..setFloat(base, 0)
          ..setFloat(base + 1, 0)
          ..setFloat(base + 2, 0)
          ..setFloat(base + 3, 0);
      }
    }

    shader
      ..setFloat(36, flipY ? 1.0 : 0.0)
      ..setImageSampler(0, sourceImage);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _ScanBeamPainter old) => true;
}

class _PortalMorphPainter extends CustomPainter {
  const _PortalMorphPainter({
    required this.shader,
    required this.beforeImage,
    required this.afterImage,
    required this.morphT,
    required this.clockSeconds,
    required this.isDarkDest,
    required this.origin,
    required this.flipBeforeY,
    required this.flipAfterY,
  });

  final ui.FragmentShader shader;
  final ui.Image beforeImage;
  final ui.Image afterImage;
  final double morphT;
  final double clockSeconds;
  final bool isDarkDest;
  final Offset origin;
  final bool flipBeforeY;
  final bool flipAfterY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, morphT)
      ..setFloat(3, clockSeconds)
      ..setFloat(4, isDarkDest ? 1.0 : 0.0)
      ..setFloat(5, origin.dx)
      ..setFloat(6, origin.dy)
      ..setFloat(7, flipBeforeY ? 1.0 : 0.0)
      ..setFloat(8, flipAfterY ? 1.0 : 0.0)
      ..setImageSampler(0, beforeImage)
      ..setImageSampler(1, afterImage);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _PortalMorphPainter old) => true;
}

class _FallbackScanBeamPainter extends CustomPainter {
  const _FallbackScanBeamPainter({required this.docRect, required this.scanT});

  final Rect docRect;
  final double scanT;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = ui.lerpDouble(docRect.top, docRect.bottom, scanT)!;
    final Rect band = Rect.fromCenter(
      center: Offset(docRect.center.dx, y),
      width: docRect.width + 24,
      height: 36,
    );
    final Paint paint = Paint()
      ..shader = const LinearGradient(
        colors: <Color>[
          Color(0x008B5CF6),
          Color(0xAA38BDF8),
          Color(0xCCF472B6),
          Color(0x00F59E0B),
        ],
      ).createShader(band);
    canvas.drawRect(band, paint);
  }

  @override
  bool shouldRepaint(covariant _FallbackScanBeamPainter old) =>
      old.scanT != scanT || old.docRect != docRect;
}

class _ViewfinderBorderlessScrimPainter extends CustomPainter {
  const _ViewfinderBorderlessScrimPainter({
    required this.rect,
    required this.radius,
  });

  final Rect rect;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect cutout = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    );
    final Path mask = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(cutout)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );
  }

  @override
  bool shouldRepaint(covariant _ViewfinderBorderlessScrimPainter old) =>
      old.rect != rect || old.radius != radius;
}
