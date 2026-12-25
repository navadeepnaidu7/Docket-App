import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/wallet/wallet_backdrop_tilt.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/motion/drift_clock.dart';
import '../../../../core/motion/smooth_curves.dart';
import '../../../../core/wallet/wallet_palette.dart';

class WalletBackdrop extends StatefulWidget {
  const WalletBackdrop({
    super.key,
    this.tabIndex = 0,
    this.tabAnimation,
    required this.items,
    required this.pageNotifier,
    this.tiltNotifier,
  });

  final int tabIndex;
  final Animation<double>? tabAnimation;
  final List<Object> items;
  final ValueNotifier<double> pageNotifier;
  final WalletBackdropTilt? tiltNotifier;

  @override
  State<WalletBackdrop> createState() => _WalletBackdropState();
}

class _WalletBackdropState extends State<WalletBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver, AmbientDrift {
  late AnimationController _colorCtrl;

  /// True once the deferred start has fired.
  bool _driftWanted = false;
  Timer? _driftTimer;

  @override
  bool get wantsDrift => _driftWanted;

  @override
  void initState() {
    super.initState();
    _colorCtrl = AnimationController(
      vsync: this,
      duration: stepSwitchDuration,
      value: widget.tabIndex.toDouble().clamp(0.0, 1.0),
    );
    // Defer looping ambient motion so the first frames stay free for layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _driftTimer = Timer(const Duration(milliseconds: 480), () {
        if (!mounted) return;
        _driftWanted = true;
        syncDrift();
      });
    });
  }

  @override
  void didUpdateWidget(WalletBackdrop old) {
    super.didUpdateWidget(old);
    if (widget.tabAnimation == null && old.tabIndex != widget.tabIndex) {
      widget.tabIndex == 1
          ? _colorCtrl.animateTo(1.0, curve: strongEaseOut)
          : _colorCtrl.animateTo(0.0, curve: strongEaseOut);
    }
  }

  @override
  void dispose() {
    _driftTimer?.cancel();
    _colorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(color: theme.scaffoldBackgroundColor),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _WalletGradientPainter(
              isDark: theme.brightness == Brightness.dark,
              drift: drift,
              tab: widget.tabAnimation ?? _colorCtrl,
              items: widget.items,
              pageNotifier: widget.pageNotifier,
              tiltNotifier: widget.tiltNotifier,
            ),
          ),
        ),
      ),
    );
  }
}

class _WalletGradientPainter extends CustomPainter {
  _WalletGradientPainter({
    required this.isDark,
    required this.drift,
    required this.tab,
    required this.items,
    required this.pageNotifier,
    required this.tiltNotifier,
  }) : super(
         repaint: Listenable.merge([drift, tab, pageNotifier, tiltNotifier]),
       );

  final bool isDark;
  static const Duration _ambientPeriod = Duration(seconds: 14);
  static const Duration _deepPeriod = Duration(seconds: 30);

  final DriftClock drift;
  final Animation<double> tab;
  final List<Object> items;
  final ValueListenable<double> pageNotifier;
  final WalletBackdropTilt? tiltNotifier;

  // Page and tab motion change the palette. Idle drift and tilt reuse it.
  double? _lastPage;
  double? _lastMix;
  late WalletPalette _palette;
  late Color _analogousPlus;
  late Color _analogousMinus;

  // Cached vignette shader & reusable Paint instances avoid per-frame
  // PictureRecorder / toImageSync GPU stalls and MaskFilter blur passes.
  Size? _vignetteSize;
  bool? _vignetteDark;
  Paint? _vignettePaint;
  final Paint _basePaint = Paint();
  final Paint _orbPaint = Paint();

  // Smooth Gaussian-like radial falloff stops matching a blurred disk without
  // executing 6 offscreen MaskFilter.blur passes or picture.toImageSync().
  static const List<double> _orbStops = <double>[
    0.0,
    0.26,
    0.50,
    0.72,
    0.88,
    1.0,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _paintScene(canvas, size);
  }

  void _paintScene(Canvas canvas, Size size) {
    final page = pageNotifier.value;
    final ticketsMix = tab.value.clamp(0.0, 1.0);
    if (_lastPage != page || _lastMix != ticketsMix) {
      _palette = WalletPalette.blended(
        items: items,
        page: page,
        ticketsMix: ticketsMix,
      );
      final HSLColor hslPrimary = HSLColor.fromColor(_palette.primary);
      _analogousPlus = hslPrimary
          .withHue((hslPrimary.hue + 40) % 360)
          .toColor();
      _analogousMinus = hslPrimary
          .withHue((hslPrimary.hue - 40 + 360) % 360)
          .toColor();
      _lastPage = page;
      _lastMix = ticketsMix;
    }
    final palette = _palette;
    final ambientProgress = drift.loop(_ambientPeriod);
    final deepProgress = drift.loop(_deepPeriod);
    final tilt = tiltNotifier?.value ?? Offset.zero;
    final isDragging = tiltNotifier?.dragging ?? false;
    final double w = size.width;
    final double h = size.height;

    // Both tabs share the neutral page colour. Colour belongs to the card; the
    // backdrop only echoes it as a halo, so switching tabs shifts the glow
    // rather than repainting the whole screen navy or maroon.
    final Color neutralBase = AppTheme.background(
      isDark ? Brightness.dark : Brightness.light,
    );
    final double tintStrength = isDark ? 0.08 : 0.05;
    _basePaint.color = Color.lerp(
      neutralBase,
      palette.ambientTint(isDark: isDark),
      tintStrength,
    )!;
    canvas.drawRect(Offset.zero & size, _basePaint);

    // Global strength of the halo. Tuned so the focused card is clearly the
    // most saturated thing on screen.
    final double halo = isDark ? 0.62 : 0.5;

    void drawOrb(
      Color color,
      double cx,
      double cy,
      double radius, {
      double blurFactor = 0.8,
    }) {
      final double alpha = color.a * halo;
      if (alpha <= 0.001) return;
      // Analytical radial falloff matching a disk convolved with a Gaussian
      // of sigma = radius * blurFactor, in 1 GPU draw call with 0 blur passes.
      final double outer = radius * (1.0 + blurFactor * 1.45);
      final Offset center = Offset(cx, cy);
      _orbPaint.shader = ui.Gradient.radial(center, outer, <Color>[
        color.withValues(alpha: alpha * 0.92),
        color.withValues(alpha: alpha * 0.72),
        color.withValues(alpha: alpha * 0.42),
        color.withValues(alpha: alpha * 0.18),
        color.withValues(alpha: alpha * 0.05),
        color.withValues(alpha: 0.0),
      ], _orbStops);
      canvas.drawCircle(center, outer, _orbPaint);
    }

    final double scrollT = items.isEmpty
        ? 0
        : (page / math.max(1, items.length - 1)).clamp(0.0, 1.0);
    final double focusY = _lerp(h * 0.38, h * 0.54, scrollT);
    final double parallaxX = _lerp(-w * 0.04, w * 0.04, scrollT);
    final double breathe = 1 + 0.06 * math.sin(ambientProgress * math.pi * 2);

    final Color analogousPlus = _analogousPlus;
    final Color analogousMinus = _analogousMinus;

    // Deep slow layer — depth without clutter.
    final double deepT = deepProgress * math.pi * 2;
    drawOrb(
      palette.ambient.withValues(alpha: isDark ? 0.07 : 0.10),
      w * 0.62 + math.cos(deepT) * w * 0.18,
      h * 0.62 + math.sin(deepT) * h * 0.10,
      w * 0.72,
      blurFactor: 1.0,
    );

    // Ambient drifting orbs (calm but visible).
    final double t1 = ambientProgress * math.pi * 2;
    drawOrb(
      palette.primary.withValues(alpha: isDark ? 0.10 : 0.14),
      w * 0.5 + math.cos(t1) * w * 0.18 + parallaxX,
      focusY + math.sin(t1) * h * 0.09,
      w * 0.58 * breathe,
    );

    final double t2 = ambientProgress * math.pi * 2 + math.pi * 0.66;
    drawOrb(
      palette.secondary.withValues(alpha: isDark ? 0.08 : 0.12),
      w * 0.42 + math.cos(t2) * w * 0.20 - parallaxX * 0.5,
      focusY + h * 0.08 + math.sin(t2) * h * 0.11,
      w * 0.62 * breathe,
    );

    final double t3 = ambientProgress * math.pi * 2 + math.pi * 1.33;
    drawOrb(
      analogousMinus.withValues(alpha: isDark ? 0.09 : 0.13),
      w * 0.58 + math.cos(t3) * w * 0.14 + parallaxX * 0.7,
      focusY - h * 0.06 + math.sin(t3) * h * 0.07,
      w * 0.56 * breathe,
    );

    // Focus orb — scroll-weighted primary glow.
    final double focusStrength = _focusIntensity(page);
    drawOrb(
      palette.primary.withValues(alpha: (isDark ? 0.14 : 0.20) * focusStrength),
      w * 0.5 + parallaxX,
      focusY,
      w * 0.48 * (0.92 + focusStrength * 0.12),
      blurFactor: 0.72,
    );

    drawOrb(
      analogousPlus.withValues(alpha: (isDark ? 0.08 : 0.12) * focusStrength),
      w * 0.72 + parallaxX * 0.4,
      focusY + h * 0.05,
      w * 0.38,
      blurFactor: 0.7,
    );

    // Tilt-reactive specular bloom.
    if (isDragging && tilt.distance > 0.01) {
      drawOrb(
        palette.secondary.withValues(alpha: isDark ? 0.12 : 0.16),
        w * (0.5 + tilt.dx * 0.22),
        h * (0.46 + tilt.dy * 0.18),
        w * 0.22,
        blurFactor: 0.55,
      );
    }

    // Soft vignette for depth (dark mode only; light mode is 0 alpha).
    if (isDark) {
      final Rect vignetteRect = Offset.zero & size;
      if (_vignetteSize != size ||
          _vignetteDark != isDark ||
          _vignettePaint == null) {
        _vignetteSize = size;
        _vignetteDark = isDark;
        _vignettePaint = Paint()
          ..shader = RadialGradient(
            center: Alignment.center,
            radius: 1.05,
            colors: [Colors.transparent, Colors.black.withValues(alpha: 0.28)],
            stops: const [0.55, 1.0],
          ).createShader(vignetteRect);
      }
      canvas.drawRect(vignetteRect, _vignettePaint!);
    }
  }

  double _focusIntensity(double page) {
    if (items.isEmpty) return 1;
    final int nearest = page.round().clamp(0, items.length - 1);
    final double distance = (page - nearest).abs();
    return (1 - distance * 0.65).clamp(0.45, 1.0);
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  bool shouldRepaint(covariant _WalletGradientPainter old) =>
      old.drift != drift ||
      old.tab != tab ||
      old.pageNotifier != pageNotifier ||
      old.isDark != isDark ||
      old.tiltNotifier != tiltNotifier ||
      old.items != items;
}
