import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../scan_morph/scan_morph_shaders.dart';

/// Full-stage overlay that renders:
/// 1. A subtle Apple-Intelligence-style prismatic edge aura around [cardRect]
///    while live OCR is tracking/locking onto the card ([liveAura] `0..1`), and
/// 2. A split-second iridescent liquid-gradient bloom that surges across and
///    covers the cropped [cardImage] inside [cardRect] ([bloomProgress] `0..1`),
///    optionally performing a crisp 3D Y-axis card-flip cue ([flipOnPeak]) for
///    front-to-back handoff.
///
/// Uses `assets/shaders/card_bloom_veil.frag` on Impeller Vulkan/OpenGLES with
/// a pure-Canvas fallback when shaders are unavailable (e.g. widget tests).
class ScannerCardBloomOverlay extends StatefulWidget {
  const ScannerCardBloomOverlay({
    super.key,
    required this.cardRect,
    this.cornerRadius = 18.0,
    this.liveAura = 0.0,
    this.bloomProgress = 0.0,
    this.cardImage,
    this.flipOnPeak = false,
  });

  final Rect cardRect;
  final double cornerRadius;

  /// Subtle ambient prismatic rim glow while live frames are recognizing (`0..1`).
  final double liveAura;

  /// Split-second full-card bloom progress (`0..1`).
  final double bloomProgress;

  /// Freshly cropped card image frozen inside [cardRect] during the bloom.
  final ui.Image? cardImage;

  /// Adds a subtle 3D Y-axis perspective tilt around the bloom peak so front ->
  /// back handoffs feel physically turned over in light.
  final bool flipOnPeak;

  @override
  State<ScannerCardBloomOverlay> createState() =>
      _ScannerCardBloomOverlayState();
}

class _ScannerCardBloomOverlayState extends State<ScannerCardBloomOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _clockCtrl;
  late final AnimationController _auraCtrl;
  ui.FragmentShader? _shader;
  ui.Image? _placeholder;
  bool _decodedFlipY = false;

  @override
  void initState() {
    super.initState();
    _clockCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    );
    _auraCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.liveAura.clamp(0.0, 1.0),
    );
    unawaited(_initShader());
  }

  Future<void> _initShader() async {
    final ScanMorphProgramBundle? bundle = await ScanMorphShaders.warmUp();
    if (!mounted || bundle == null) return;
    setState(() {
      _shader = bundle.cardBloom.fragmentShader();
      _placeholder = bundle.placeholderImage;
      _decodedFlipY = bundle.decodedSamplerFlipY;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock();
  }

  @override
  void didUpdateWidget(covariant ScannerCardBloomOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final double targetAura = widget.liveAura.clamp(0.0, 1.0);
    if ((targetAura - oldWidget.liveAura).abs() > 0.001) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _auraCtrl.value = targetAura;
      } else {
        _auraCtrl.animateTo(targetAura, curve: Curves.easeOutCubic);
      }
    }
    _syncClock();
  }

  void _syncClock() {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bool active =
        !reduceMotion &&
        TickerMode.valuesOf(context).enabled &&
        (widget.liveAura > 0.001 ||
            _auraCtrl.value > 0.001 ||
            widget.bloomProgress > 0.001);
    if (active && !_clockCtrl.isAnimating) {
      _clockCtrl.repeat();
    } else if (!active && _clockCtrl.isAnimating) {
      _clockCtrl.stop();
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    _clockCtrl.dispose();
    _auraCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cardRect.isEmpty) return const SizedBox.shrink();

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_clockCtrl, _auraCtrl]),
        builder: (BuildContext context, Widget? _) {
          final double aura = _auraCtrl.value;
          final double bloom = widget.bloomProgress.clamp(0.0, 1.0);
          if (aura < 0.005 && bloom < 0.005) {
            return const SizedBox.shrink();
          }

          final double clockSeconds = _clockCtrl.value * 30.0;
          final ui.FragmentShader? shader = _shader;
          final ui.Image? placeholder = _placeholder;

          Widget painted;
          if (shader != null && placeholder != null) {
            painted = CustomPaint(
              painter: _CardBloomShaderPainter(
                shader: shader,
                cardRect: widget.cardRect,
                cornerRadius: widget.cornerRadius,
                bloom: bloom,
                edgeAura: aura,
                clockSeconds: clockSeconds,
                cardImage: widget.cardImage,
                placeholder: placeholder,
                flipY: _decodedFlipY,
              ),
              child: const SizedBox.expand(),
            );
          } else {
            painted = CustomPaint(
              painter: _FallbackCardBloomPainter(
                cardRect: widget.cardRect,
                cornerRadius: widget.cornerRadius,
                bloom: bloom,
                edgeAura: aura,
              ),
              child: const SizedBox.expand(),
            );
          }

          // Subtle 3D perspective turn around the card center during peak bloom
          // when flipping front -> back so the handoff feels genuinely physical.
          if (widget.flipOnPeak && bloom > 0.30 && bloom < 0.86) {
            final double turnT = ((bloom - 0.30) / 0.56).clamp(0.0, 1.0);
            final double angleY = math.sin(turnT * math.pi) * 0.24;
            final Matrix4 m = Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angleY);
            return Transform(
              alignment: Alignment.center,
              origin: Offset(
                widget.cardRect.center.dx -
                    MediaQuery.sizeOf(context).width * 0.5,
                widget.cardRect.center.dy -
                    MediaQuery.sizeOf(context).height * 0.5,
              ),
              transform: m,
              child: painted,
            );
          }

          return painted;
        },
      ),
    );
  }
}

class _CardBloomShaderPainter extends CustomPainter {
  const _CardBloomShaderPainter({
    required this.shader,
    required this.cardRect,
    required this.cornerRadius,
    required this.bloom,
    required this.edgeAura,
    required this.clockSeconds,
    required this.cardImage,
    required this.placeholder,
    required this.flipY,
  });

  final ui.FragmentShader shader;
  final Rect cardRect;
  final double cornerRadius;
  final double bloom;
  final double edgeAura;
  final double clockSeconds;
  final ui.Image? cardImage;
  final ui.Image placeholder;
  final bool flipY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bool hasCard = cardImage != null && bloom > 0.001;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, cardRect.left)
      ..setFloat(3, cardRect.top)
      ..setFloat(4, cardRect.width)
      ..setFloat(5, cardRect.height)
      ..setFloat(6, cornerRadius)
      ..setFloat(7, bloom)
      ..setFloat(8, edgeAura)
      ..setFloat(9, clockSeconds)
      ..setFloat(10, hasCard ? 1.0 : 0.0)
      ..setFloat(11, flipY ? 1.0 : 0.0)
      ..setImageSampler(0, hasCard ? cardImage! : placeholder);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _CardBloomShaderPainter old) => true;
}

class _FallbackCardBloomPainter extends CustomPainter {
  const _FallbackCardBloomPainter({
    required this.cardRect,
    required this.cornerRadius,
    required this.bloom,
    required this.edgeAura,
  });

  final Rect cardRect;
  final double cornerRadius;
  final double bloom;
  final double edgeAura;

  @override
  void paint(Canvas canvas, Size size) {
    final double surge = math.sin(math.min(bloom / 0.78, 1.0) * math.pi);
    final double scale = 1.0 + 0.04 * surge;
    final Rect scaled = Rect.fromCenter(
      center: cardRect.center,
      width: cardRect.width * scale,
      height: cardRect.height * scale,
    );
    final RRect rr = RRect.fromRectAndRadius(
      scaled,
      Radius.circular(cornerRadius * scale),
    );

    final double alpha = math.max(edgeAura * 0.45, surge * 0.82);
    if (alpha <= 0.005) return;

    final Shader grad = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[
        Color(0xFF8B5CF6),
        Color(0xFF38BDF8),
        Color(0xFFF472B6),
        Color(0xFFF59E0B),
      ],
    ).createShader(scaled);

    canvas.drawRRect(
      rr,
      Paint()
        ..shader = grad
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14)
        ..color = Colors.white.withValues(alpha: alpha),
    );

    if (bloom > 0.01) {
      final double fillAlpha = (surge * 0.78).clamp(0.0, 0.85);
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = grad
          ..color = Colors.white.withValues(alpha: fillAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FallbackCardBloomPainter old) =>
      old.cardRect != cardRect ||
      old.bloom != bloom ||
      old.edgeAura != edgeAura;
}
