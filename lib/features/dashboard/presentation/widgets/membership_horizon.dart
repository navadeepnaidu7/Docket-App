import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Docket's fixed blue and violet light, shared by every horizon.
/// Card schemes and wallet contents never alter this surface.
class MembershipHorizon extends StatefulWidget {
  const MembershipHorizon({super.key});

  static const palette = <Color>[
    Color(0xFF648BFF),
    Color(0xFF796DDD),
    Color(0xFFABA8FF),
  ];

  @override
  State<MembershipHorizon> createState() => _MembershipHorizonState();
}

class _MembershipHorizonState extends State<MembershipHorizon>
    with TickerProviderStateMixin {
  late final _light = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  late final _bloom = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  );
  late final Listenable _repaint = Listenable.merge([_light, _bloom]);
  bool _entered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _light.stop();
      _light.value = 0;
      _bloom.value = 1;
      _entered = true;
    } else {
      if (!_entered) {
        _entered = true;
        _bloom.forward();
      }
      if (!_light.isAnimating) _light.repeat();
    }
  }

  @override
  void dispose() {
    _light.dispose();
    _bloom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _HorizonLight(
              background: background,
              dark: dark,
              light: _light,
              bloomCtrl: _bloom,
              repaint: _repaint,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _HorizonLight extends CustomPainter {
  _HorizonLight({
    required this.background,
    required this.dark,
    required this.light,
    required this.bloomCtrl,
    required super.repaint,
  });

  static const colors = MembershipHorizon.palette;
  static final List<Color> _lightModeColors = colors.map((c) {
    final hsl = HSLColor.fromColor(c);
    return hsl.withSaturation(hsl.saturation * 0.6).toColor();
  }).toList(growable: false);

  final Color background;
  final bool dark;
  final Animation<double> light;
  final Animation<double> bloomCtrl;

  final Paint _outerPaint = Paint();
  final Paint _innerPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final double bloom = Curves.easeOutCubic.transform(bloomCtrl.value);
    if (bloom == 0) return;
    final double phase = light.value * 2 * math.pi;
    final double radius = size.width * 0.76;
    // Feather extends outer radius cleanly without a sigma=32 GPU blur pass.
    final double outerRadius = radius + 48;
    final Offset center = Offset(size.width / 2, size.height * 0.23 + radius);
    final Rect circle = Rect.fromCircle(center: center, radius: outerRadius);
    final List<Color> baseColors = dark ? colors : _lightModeColors;

    Color tint(int i, double strength) =>
        Color.lerp(background, baseColors[i % baseColors.length], strength * bloom)!;

    final double strength = dark ? 0.48 : 0.24;
    final double sinPhase = math.sin(phase) * 0.06;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // The light expands from below the screen, without moving any content.
    final double scale = 0.78 + 0.22 * bloom;
    canvas.translate(
      size.width / 2,
      size.height + size.height * 0.2 * (1 - bloom),
    );
    canvas.scale(scale);
    canvas.translate(-size.width / 2, -size.height);
    _outerPaint.shader = RadialGradient(
      center: Alignment(sinPhase, -0.88),
      radius: 0.78,
      colors: [
        tint(0, strength),
        tint(1, strength * 0.55),
        tint(1, strength * 0.08),
        background.withValues(alpha: 0),
      ],
      stops: const [0, 0.48, 0.86, 1],
    ).createShader(circle);
    canvas.drawCircle(center, outerRadius, _outerPaint);

    // A broad inner reflection changes gently without moving the silhouette.
    _innerPaint.shader = RadialGradient(
      center: Alignment(0.12 + sinPhase, -0.84),
      radius: 0.50,
      colors: [
        colors.last.withValues(alpha: (dark ? 0.09 : 0.04) * bloom),
        colors.last.withValues(alpha: (dark ? 0.03 : 0.015) * bloom),
        colors.last.withValues(alpha: 0),
      ],
      stops: const [0, 0.65, 1],
    ).createShader(circle);
    canvas.drawCircle(center, outerRadius, _innerPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HorizonLight old) =>
      background != old.background ||
      dark != old.dark ||
      light != old.light ||
      bloomCtrl != old.bloomCtrl;
}
