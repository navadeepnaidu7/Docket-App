import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class DotGlobeWidget extends StatefulWidget {
  const DotGlobeWidget({super.key, this.size = 200.0, this.isDark = true});

  final double size;
  final bool isDark;

  @override
  State<DotGlobeWidget> createState() => _DotGlobeWidgetState();
}

class _DotGlobeWidgetState extends State<DotGlobeWidget>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _rotationController;
  final ValueNotifier<Offset> _manualAngles = ValueNotifier<Offset>(
    const Offset(0.0, 0.25), // dx: manualAngleY, dy: manualAngleX
  );
  Offset? _lastPanOffset;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRotation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncRotation();
  }

  void _syncRotation() {
    final bool run = _foreground && !MediaQuery.disableAnimationsOf(context);
    if (run && !_rotationController.isAnimating) {
      _rotationController.repeat();
    } else if (!run && _rotationController.isAnimating) {
      _rotationController.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotationController.dispose();
    _manualAngles.dispose();
    super.dispose();
  }

  void _onPanStart(DragStartDetails details) {
    _lastPanOffset = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_lastPanOffset == null) return;
    final Offset delta = details.localPosition - _lastPanOffset!;
    _lastPanOffset = details.localPosition;
    final Offset cur = _manualAngles.value;
    _manualAngles.value = Offset(
      cur.dx + delta.dx * 0.008,
      (cur.dy - delta.dy * 0.008).clamp(-0.8, 0.8),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.size, widget.size),
          painter: DotGlobePainter(
            rotation: _rotationController,
            manualAngles: _manualAngles,
            isDark: widget.isDark,
          ),
        ),
      ),
    );
  }
}

class DotGlobePainter extends CustomPainter {
  DotGlobePainter({
    this.angleY = 0.0,
    this.angleX = 0.25,
    required this.isDark,
    this.rotation,
    this.manualAngles,
  }) : super(
         repaint: rotation != null || manualAngles != null
             ? Listenable.merge(<Listenable?>[rotation, manualAngles])
             : null,
       );

  final double angleY;
  final double angleX;
  final bool isDark;
  final Animation<double>? rotation;
  final ValueNotifier<Offset>? manualAngles;

  // Land-only sphere coordinates packed tightly as (x, y, z) triples.
  static final Float32List _landCoords = _generateLandCoords(1200);
  static final int _landCount = _landCoords.length ~/ 3;

  // Depth buckets for zero-allocation batched drawRawPoints.
  static const int _buckets = 8;
  static final List<Float32List> _bucketBufs = List<Float32List>.generate(
    _buckets,
    (_) => Float32List(_landCount * 2),
  );
  static final Int32List _bucketLens = Int32List(_buckets);
  static final List<Paint> _bucketPaintsDark = _makeBucketPaints(true);
  static final List<Paint> _bucketPaintsLight = _makeBucketPaints(false);

  // Cached static sphere shader per (size, isDark).
  Size? _cachedSize;
  bool? _cachedDark;
  Paint? _cachedBgPaint;
  Paint? _cachedRimPaint;

  static Float32List _generateLandCoords(int count) {
    final double phi = (1 + math.sqrt(5)) / 2;
    final tmp = <double>[];
    for (int i = 0; i < count; i++) {
      final double y = 1 - (i / (count - 1)) * 2;
      final double radiusAtY = math.sqrt(1 - y * y);
      final double theta = 2 * math.pi * i / phi;
      final double x = math.cos(theta) * radiusAtY;
      final double z = math.sin(theta) * radiusAtY;
      final double noise =
          math.sin(x * 4.5) * math.cos(y * 4.5) * math.sin(z * 4.5);
      if (noise > -0.15) {
        tmp.add(x);
        tmp.add(y);
        tmp.add(z);
      }
    }
    return Float32List.fromList(tmp);
  }

  static List<Paint> _makeBucketPaints(bool dark) {
    final Color dotColor = dark
        ? const Color(0xFFF2F2F7)
        : const Color(0xFF1C1C1E);
    return List<Paint>.generate(_buckets, (int b) {
      // Midpoint z2 across [-0.05, 1.0] mapped to zNorm in [0.475, 1.0].
      final double z2 = -0.05 + (b + 0.5) / _buckets * 1.05;
      final double zNorm = (z2 + 1.0) / 2.0;
      final double dotRadius = (0.7 + zNorm * 1.3).clamp(0.5, 2.2);
      final double opacity = (0.25 + zNorm * 0.75).clamp(0.1, 1.0);
      return Paint()
        ..color = dotColor.withValues(alpha: opacity)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = dotRadius * 2.0;
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = math.min(size.width, size.height) * 0.44;
    final Offset center = Offset(size.width / 2, size.height / 2);

    if (_cachedSize != size || _cachedDark != isDark || _cachedBgPaint == null) {
      _cachedSize = size;
      _cachedDark = isDark;
      final Color rimColor = isDark
          ? const Color(0xFF5E5CE6).withValues(alpha: 0.18)
          : const Color(0xFF2F6FED).withValues(alpha: 0.12);
      _cachedBgPaint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
            isDark ? const Color(0xFF1C1C1E) : const Color(0xFFD1D1D6),
            isDark ? const Color(0xFF0F0F12) : const Color(0xFFB0B0B5),
          ],
          stops: const <double>[0.0, 0.75, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      _cachedRimPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = rimColor;
    }

    canvas.drawCircle(center, radius, _cachedBgPaint!);
    canvas.drawCircle(center, radius, _cachedRimPaint!);

    final Offset? manual = manualAngles?.value;
    final double curAngleY = rotation != null
        ? rotation!.value * math.pi * 2 + (manual?.dx ?? angleY)
        : angleY;
    final double curAngleX = manual?.dy ?? angleX;

    final double cosY = math.cos(curAngleY);
    final double sinY = math.sin(curAngleY);
    final double cosX = math.cos(curAngleX);
    final double sinX = math.sin(curAngleX);

    final double cx = center.dx;
    final double cy = center.dy;
    final Float32List coords = _landCoords;
    final int coordLen = coords.length;
    final Int32List lens = _bucketLens;
    lens.fillRange(0, _buckets, 0);

    const double invSpan = _buckets / 1.0501;
    for (int i = 0; i < coordLen; i += 3) {
      final double x = coords[i];
      final double y = coords[i + 1];
      final double z = coords[i + 2];

      final double x1 = x * cosY - z * sinY;
      final double z1 = x * sinY + z * cosY;
      final double z2 = y * sinX + z1 * cosX;
      if (z2 <= -0.05) continue;

      final double y2 = y * cosX - z1 * sinX;
      int b = ((z2 + 0.05) * invSpan).toInt();
      if (b < 0) {
        b = 0;
      } else if (b >= _buckets) {
        b = _buckets - 1;
      }
      final int pos = lens[b];
      final Float32List buf = _bucketBufs[b];
      buf[pos] = cx + x1 * radius;
      buf[pos + 1] = cy + y2 * radius;
      lens[b] = pos + 2;
    }

    final List<Paint> paints = isDark ? _bucketPaintsDark : _bucketPaintsLight;
    for (int b = 0; b < _buckets; b++) {
      final int len = lens[b];
      if (len == 0) continue;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_bucketBufs[b], 0, len),
        paints[b],
      );
    }
  }

  @override
  bool shouldRepaint(covariant DotGlobePainter oldDelegate) {
    return oldDelegate.angleY != angleY ||
        oldDelegate.angleX != angleX ||
        oldDelegate.isDark != isDark ||
        oldDelegate.rotation != rotation ||
        oldDelegate.manualAngles != manualAngles;
  }
}
