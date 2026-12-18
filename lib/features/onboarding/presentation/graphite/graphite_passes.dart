import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import 'graphite_brands.dart';
import 'graphite_kit.dart';
import 'graphite_motion.dart';

/// Bookings from connected accounts converge in the wallet. Times are relative to entering the page.
extension GraphitePasses on GraphitePen {
  static const int _count = 72;
  static const double _tau = 2 * math.pi;
  static const Color _white = Color(0xFFFFFFFF);
  static const Rect _bounds = Rect.fromLTRB(-144, -95, 144, 95);
  static final RRect _round = RRect.fromRectAndRadius(
    _bounds,
    const Radius.circular(22),
  );
  static final Path _ticket = Path.combine(
    PathOperation.difference,
    Path()..addRRect(_round),
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(-144, 0), radius: 8))
      ..addOval(Rect.fromCircle(center: const Offset(144, 0), radius: 8)),
  );

  // Match equal distances around each contour, starting at twelve o'clock.
  // The first sample of an RRect can vary between rendering backends.
  static final List<Offset> _rim = _sampleRim();
  static List<Offset> _sampleRim() {
    final Path path = Path()
      ..moveTo(0, -101)
      ..lineTo(122, -101)
      ..arcToPoint(const Offset(150, -73), radius: const Radius.circular(28))
      ..lineTo(150, 73)
      ..arcToPoint(const Offset(122, 101), radius: const Radius.circular(28))
      ..lineTo(-122, 101)
      ..arcToPoint(const Offset(-150, 73), radius: const Radius.circular(28))
      ..lineTo(-150, -73)
      ..arcToPoint(const Offset(-122, -101), radius: const Radius.circular(28))
      ..close();
    final ui.PathMetric edge = path.computeMetrics().first;
    return List<Offset>.generate(
      _count,
      (int i) => edge.getTangentForOffset(edge.length * i / _count)!.position,
    );
  }

  // The provider intro runs once. After it settles, only the stack cycles.
  static const double _firstTurn = 4.05;
  static const double _interval = 2.65;

  void connectPasses(double t) {
    final double gather = GraphiteMotion.at(
      t,
      1.02,
      0.78,
      GraphiteMotion.inOut,
    );
    final double open = GraphiteMotion.at(t, 1.54, 0.78, GraphiteMotion.inOut);
    final double stack = GraphiteMotion.at(t, 1.85, 0.74, GraphiteMotion.inOut);
    final double ink = GraphiteMotion.smoothstep(2.18, 2.92, t);
    final double cycle = math.max(0, t - _firstTurn) / _interval;
    final int first = cycle.floor();
    final double phase = (cycle - first) * _interval;
    final double turn = GraphiteMotion.at(phase, 0, 1.08, GraphiteMotion.inOut);
    final double colour = GraphiteMotion.smoothstep(0.46, 1.06, phase);
    final double drift = math.sin(t * 0.98);
    final double y = 49 * stack;
    const List<GraphiteBrand> brands = GraphiteBrand.values;
    GraphiteBrand brand(int i) => brands[(first + i) % brands.length];
    Color blend(Color Function(GraphiteBrand) value) =>
        Color.lerp(value(brand(0)), value(brand(1)), colour)!;
    glow(
      Offset(0, y),
      168 + 70 * stack,
      t,
      0.83,
      first: Color.lerp(Graphite.violet, blend((b) => b.glow), ink)!,
      second: Color.lerp(Graphite.amber, blend((b) => b.accent), ink)!,
    );

    Matrix4 pose(double depth, double exit) {
      final double fan = GraphiteMotion.spring(
        t - 2.16 - depth * 0.045,
        damping: 0.84,
        period: 0.73,
      );
      return graphitePose(
        y: y - depth * 50 * fan + 121 * exit,
        z: -depth * 42 * stack + 68 * exit,
        rx: 0.035 * stack - 0.5 * exit,
        ry: drift * 0.05 * stack,
      );
    }

    if (stack > 0) {
      layer(stack, 5 * (1 - stack), () {
        // Before the index changes the outgoing pass is already invisible
        // and its graphite copy has slid up behind the other passes.
        for (int i = brands.length; i >= 0; i--) {
          final bool rear = i == brands.length;
          final double exit = i == 0 ? turn : 0;
          final double depth = math.max(0, i - turn);
          final double alpha = rear
              ? GraphiteMotion.smoothstep(0.44, 1, turn)
              : 1 - GraphiteMotion.smoothstep(0.12, 0.86, exit);
          if (alpha <= 0.004) continue;
          final Matrix4 card = pose(depth, exit);
          final GraphiteBrand pass = brand(i);
          final double tint = switch (i) {
            0 => ink,
            1 => colour,
            _ => 0,
          };
          layer(alpha, 6 * exit, () {
            slab(card, _ticket, _bounds, light: drift * 0.34);
            at(card, () {
              if (tint > 0) _wash(pass, tint, drift);
              // The opening mark is drawn outside the stack dissolve.
              if (i > 0 || stack == 1) {
                _passMark(pass, 1 - depth.clamp(0.0, 1.0));
              }
            });
          });
        }
      });
    }
    if (stack == 1) return;
    final double dots = 1 - GraphiteMotion.smoothstep(2.15, 2.5, t);
    final Matrix4 front = pose(0, 0);
    if (dots > 0) _connections(t, gather, open, dots, front);
    final double flip = GraphiteMotion.at(t, 1.56, 0.74, GraphiteMotion.inOut);
    if (flip < 0.5) {
      final double pulse = math.sin(gather * math.pi) * 6;
      docketMark(graphitePose(ry: flip * math.pi), 62 + pulse + 12 * flip);
    } else {
      at(front..rotateY((flip - 1) * math.pi), () => _passMark(brand(0), 1));
    }
  }

  void _passMark(GraphiteBrand brand, double focus) {
    final double small = math.min(66, brand.mark.aspectRatio * 28);
    final double large = switch (brand) {
      GraphiteBrand.emirates => 105,
      GraphiteBrand.district => 138,
      GraphiteBrand.indigo => 146,
      GraphiteBrand.bookMyShow => 77,
    };
    canvas.save();
    canvas.translate(0, -72 * (1 - focus));
    _logo(
      brand,
      GraphiteMotion.mix(small, large, focus),
      Color.lerp(const Color(0xFF95949B), _white, focus)!,
    );
    canvas.restore();
  }

  // Each pair of sources owns a quarter of the ring. Alternate brand
  // marks and quieter category glyphs so the orbit can suggest more issuers.
  static const _pairs = <(GraphiteBrand, GraphiteDoc, Color)>[
    (GraphiteBrand.emirates, GraphiteDoc.train, Color(0xFF96C7F0)),
    (GraphiteBrand.district, GraphiteDoc.film, Color(0xFFDEA0EF)),
    (GraphiteBrand.indigo, GraphiteDoc.bus, Color(0xFF84E2CA)),
    (GraphiteBrand.bookMyShow, GraphiteDoc.flight, Color(0xFFFFC486)),
  ];

  void _connections(
    double t,
    double gather,
    double open,
    double opacity,
    Matrix4 pose,
  ) {
    final int sources = _pairs.length * 2;
    assert(_count % sources == 0);
    final int perSource = _count ~/ sources;
    final double turn = GraphiteMotion.at(t, 0, 1.5) * 0.24 - 0.21;
    final double reveal = GraphiteMotion.at(t, 0, 0.53);
    final double visible =
        reveal * (1 - GraphiteMotion.smoothstep(0.07, 0.80, gather));
    final Paint point = Paint();
    for (int k = 0; k < sources; k++) {
      final bool symbol = k.isOdd;
      final (GraphiteBrand brand, GraphiteDoc kind, Color tint) =
          _pairs[k ~/ 2];
      final double start = k * _tau / sources - 3 * math.pi / 4 + turn;
      final double angle = start + gather * 0.64;
      final Offset source = Offset.fromDirection(
        angle,
        ((symbol ? 151 : 146) + (1 - reveal) * 24) * (1 - 0.20 * gather),
      );
      if (visible > 0.004) {
        if (!symbol) {
          glow(
            source,
            92,
            t,
            visible * 0.77,
            first: brand.glow,
            second: brand.deep,
          );
        }
        at(
          graphitePose(x: source.dx, y: source.dy, s: 0.58 + 0.42 * visible),
          () {
            if (symbol) {
              glyph(
                kind.glyph,
                Offset.zero,
                27,
                Color.lerp(
                  tint,
                  _white,
                  0.47,
                )!.withValues(alpha: visible * 0.86),
              );
            } else {
              _logo(brand, brand.mark.width, _white.withValues(alpha: visible));
            }
          },
        );
      }
      at(pose, () {
        for (int j = 0; j < perSource; j++) {
          final int i = k * perSource + j;
          final double f = j / perSource;
          final double arc = start + 0.87 * f * f;
          final Offset trail = Offset.fromDirection(
            arc,
            GraphiteMotion.mix(symbol ? 119 : 97, 46, f),
          );
          final Offset ring = Offset.fromDirection(
            (i / _count - 0.25) * _tau - (1 - gather) * 0.65,
            66 + 16 * math.sin(open * math.pi),
          );
          final Offset p = Offset.lerp(
            Offset.lerp(trail, ring, gather)!,
            _rim[i],
            open,
          )!;
          final double signal = (t - (symbol ? 0.26 : 0.12)) * 1.08 - f;
          final double peak = math.exp(-signal * signal * 31);
          final double lit = GraphiteMotion.smoothstep(-0.24, 0.1, signal);
          final Color hue = symbol
              ? Color.lerp(Graphite.mark, tint, lit)!
              : Color.lerp(brand.glow, brand.accent, lit)!;
          final Color light = Color.lerp(hue, _white, peak)!;
          point.color = Color.lerp(light, const Color(0xFFBDBCC4), open)!
              .withValues(
                alpha:
                    reveal * opacity * (0.54 + 0.46 * math.max(peak, gather)),
              );
          canvas.drawCircle(p, 1.6 + peak * 1.55 + 0.45 * gather, point);
        }
      });
    }
  }

  void _logo(GraphiteBrand brand, double width, [Color ink = _white]) {
    final ui.Image? image = brand.image;
    if (image == null) {
      glyph(brand.icon, Offset.zero, width * 0.58, ink);
      return;
    }
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: width,
        height: width / brand.mark.aspectRatio,
      ),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(ink, BlendMode.srcIn),
    );
  }

  // The graphite finish remains visible until the pass reaches the front.
  void _wash(GraphiteBrand brand, double tint, double drift) {
    canvas.drawPath(
      _ticket,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(0.18 * drift, -0.34),
          radius: 1.24,
          colors: <Color>[
            brand.body.withValues(alpha: tint),
            brand.deep.withValues(alpha: tint),
          ],
        ).createShader(_bounds),
    );
    canvas.drawPath(
      _ticket,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            brand.accent.withValues(alpha: 0.53 * tint),
            brand.body.withValues(alpha: tint),
          ],
        ).createShader(_bounds),
    );
  }
}

extension on GraphiteBrand {
  bool get flight =>
      this == GraphiteBrand.emirates || this == GraphiteBrand.indigo;
  IconData get icon =>
      flight ? CupertinoIcons.airplane : CupertinoIcons.film_fill;
}
