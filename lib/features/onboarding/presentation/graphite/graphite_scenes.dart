import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'graphite_brands.dart';
import 'graphite_kit.dart';
import 'graphite_motion.dart';
import 'graphite_pages.dart';

/// Everything one frame of the stage needs. Mutated in place by the ticker,
/// which then pokes the painter's repaint listenable.
class GraphiteFrame {
  /// Pages in visiting order; [page] is a continuous index into it.
  List<GraphitePage> slots = graphitePages;
  double page = 0;

  /// Clock at which each slot's illustration began, null until it is reached.
  List<double?> starts = List<double?>.filled(graphitePages.length, null);
  double time = 0;

  /// Launch fade, 0 to 1.
  double reveal = 0;
  bool reduceMotion = false;

  double elapsed(int slot) =>
      starts[slot] == null ? 0 : math.max(0, time - starts[slot]!);
}

const Color _white = Color(0xFFFFFFFF);

/// The illustration area. One phone is shared by the three middle pages and
/// re-posed between them, so moving on feels like turning an object in the
/// hand while its contents dissolve.
class GraphiteStagePainter extends CustomPainter {
  GraphiteStagePainter({
    required this.frame,
    required this.region,
    required super.repaint,
  });

  final GraphiteFrame frame;

  /// Where the illustration may sit, in widget coordinates.
  final Rect region;

  static const double designWidth = 402;
  static const double designHeight = 400;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = math.min(
      region.width / designWidth,
      region.height / designHeight,
    );
    // Offscreen layers are sized to the clip, so it stops where the sink
    // below has already turned everything black.
    final Rect view = Rect.fromLTRB(
      0,
      0,
      size.width,
      math.min(size.height, region.bottom + 42 * scale),
    );
    final GraphitePen pen = GraphitePen(
      canvas,
      view: view,
      origin: region.center,
      scale: scale,
    );
    canvas.save();
    canvas.clipRect(view);
    canvas.translate(region.center.dx, region.center.dy);
    canvas.scale(scale);
    final double intro = GraphiteMotion.out.transform(frame.reveal);
    pen.dissolve(intro, (1 - intro) * 18, () => _scenes(pen));
    canvas.restore();

    // Whatever runs past the region sinks into the page behind the copy.
    final double fade = 84 * scale;
    final Rect sink = Rect.fromLTRB(
      0,
      region.bottom - fade,
      size.width,
      region.bottom + fade * 0.5,
    );
    canvas.drawRect(
      sink,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0x00000000),
            Color(0xD9000000),
            Color(0xFF000000),
          ],
          stops: <double>[0, 0.62, 1],
        ).createShader(sink),
    );
    canvas.drawRect(
      Rect.fromLTRB(0, sink.bottom - 0.5, size.width, size.height),
      Paint()..color = Graphite.page,
    );
  }

  void _scenes(GraphitePen pen) {
    final int last = frame.slots.length - 1;
    final int a = frame.page.floor().clamp(0, last);
    final int b = math.min(a + 1, last);
    final double f = (frame.page - a).clamp(0.0, 1.0);

    final _Phone pa = _phone(a);
    final _Phone pb = _phone(b);
    final _Phone phone = _Phone.lerp(pa, pb, GraphiteMotion.inOut.transform(f));
    if (phone.alpha > 0.004) {
      pen.dissolve(
        phone.alpha,
        (1 - phone.alpha) * 16,
        () => pen.phoneBody(phone.pose, phone.light),
      );
    }

    for (final int slot in <int>{a, b}) {
      final double d = slot - frame.page;
      final double near = 1 - GraphiteMotion.smoothstep(0.12, 0.86, d.abs());
      final double fade = _clock(slot).$2;
      final double alpha = near * fade;
      if (alpha <= 0.004) continue;
      pen.dissolve(alpha, math.max((1 - near) * 18, (1 - fade) * 14), () {
        // Leaving content keeps coming toward you; the next page arrives
        // from behind it.
        final Matrix4 camera = pen.camera;
        pen.camera = camera.clone()..translateByDouble(0, 0, -d * 190, 1);
        _draw(pen, slot, phone);
        pen.camera = camera;
      });
    }
  }

  /// Scene time, and how present the scene is as it leaves for a replay.
  (double, double) _clock(int slot) {
    final GraphitePage page = frame.slots[slot];
    if (frame.reduceMotion) return (page.rest, 1);
    final double raw = frame.elapsed(slot);
    final double? loop = page.loop;
    if (loop == null) return (raw, 1);
    final double t = raw % loop;
    final double leave = GraphiteMotion.smoothstep(loop - 0.7, loop - 0.1, t);
    // The other scenes build themselves up from nothing on a replay.
    final double enter = page.scene == GraphiteScene.order
        ? GraphiteMotion.at(t, 0, 0.6)
        : 1;
    return (t, (1 - leave) * enter);
  }

  _Phone _phone(int slot) {
    final double t = _clock(slot).$1;
    final double sway = frame.reduceMotion ? 0 : math.sin(frame.time * 0.8);
    switch (frame.slots[slot].scene) {
      case GraphiteScene.onDevice:
        return _Phone(y: 72, ry: sway * 0.05, light: sway * 0.5);
      case GraphiteScene.autoAdd:
        // Lies back to catch what drops, then stands up to show it. The
        // replay lies back down while its contents are faded out.
        final double up =
            GraphiteMotion.at(t, 3.4, 1.1, GraphiteMotion.inOut) *
            (1 - GraphiteMotion.smoothstep(8.1, 9.15, t));
        return _Phone(
          y: GraphiteMotion.mix(128, 72, up),
          z: GraphiteMotion.mix(-40, 0, up),
          rx: GraphiteMotion.mix(0.92, 0, up),
          rz: GraphiteMotion.mix(sway * 0.05, 0, up),
          ry: up * sway * 0.04,
          light: GraphiteMotion.mix(-0.6, 0.4, up) + sway * 0.2,
        );
      case GraphiteScene.live:
        return _Phone(
          x: -8,
          y: 78,
          rx: 0.12,
          ry: -0.42 + sway * 0.05,
          rz: 0.03,
          light: 0.5 + sway * 0.3,
        );
      case GraphiteScene.welcome:
      case GraphiteScene.order:
      case GraphiteScene.ready:
        return const _Phone(y: 250, z: -80, rx: 0.2, alpha: 0);
    }
  }

  void _draw(GraphitePen pen, int slot, _Phone phone) {
    final double t = _clock(slot).$1;
    switch (frame.slots[slot].scene) {
      case GraphiteScene.welcome:
        _welcome(pen, t);
      case GraphiteScene.onDevice:
        _onDevice(pen, t, phone);
      case GraphiteScene.autoAdd:
        _autoAdd(pen, t, phone);
      case GraphiteScene.live:
        _live(pen, t, phone);
      case GraphiteScene.order:
        _order(pen, t);
      case GraphiteScene.ready:
        _ready(pen, t);
    }
  }

  // ── 1. Everything you carry, turning into Docket ──────────────────────────

  void _welcome(GraphitePen pen, double t) {
    const List<(GraphiteDoc, double, double)> docs =
        <(GraphiteDoc, double, double)>[
          (GraphiteDoc.passport, 184, 254),
          (GraphiteDoc.id, 278, 176),
          (GraphiteDoc.payment, 278, 176),
          (GraphiteDoc.flight, 278, 176),
        ];
    double turn = 0;
    for (int k = 0; k < 3; k++) {
      turn += GraphiteMotion.at(t, 0.95 + k, 0.95, GraphiteMotion.inOut);
    }
    final double join = GraphiteMotion.at(t, 4.4, 1, GraphiteMotion.inOut);
    final double mark = GraphiteMotion.at(t, 4.95, 1.1);
    final double ring = 184 * (1 - join);

    pen.glow(const Offset(0, 4), 190, frame.time, mark * 0.9);

    final List<int> order = <int>[0, 1, 2, 3]
      ..sort((int i, int j) {
        double z(int k) => math.cos((k - turn) * math.pi / 2);
        return z(i).compareTo(z(j));
      });
    for (final int i in order) {
      final double a = (i - turn) * math.pi / 2;
      final double near = (math.cos(a) + 1) / 2;
      final double enter = GraphiteMotion.at(t, i == 0 ? 0 : 0.15 * i, 0.8);
      final double alpha =
          GraphiteMotion.mix(
            0.1,
            1,
            GraphiteMotion.smoothstep(0.1, 0.95, near),
          ) *
          (1 - GraphiteMotion.smoothstep(0.45, 1, join)) *
          enter;
      final double focus = GraphiteMotion.smoothstep(0.82, 1, near);
      final (GraphiteDoc kind, double w, double h) = docs[i];
      pen.layer(
        alpha,
        (1 - near) * 5 + join * 12 + (1 - enter) * 10,
        () => pen.doc(
          kind,
          graphitePose(
            x: ring * math.sin(a) * 1.02,
            y: -(1 - near) * 34 * (1 - join) + 8,
            z: ring * (math.cos(a) - 1) - join * 60,
            ry: math.sin(a) * 1.05 + join * 1.2,
            rx: 0.05,
            s: 1 - join * 0.5,
          ),
          w: w,
          h: h,
          light: math.sin(a) * 0.9 + 0.15 * math.sin(frame.time),
          lit: focus * (1 - join),
        ),
      );
    }

    pen.layer(mark, (1 - mark) * 16, () {
      pen.docketMark(
        graphitePose(
          y: 4,
          ry: (1 - mark) * -1.5 + math.sin(frame.time * 0.8) * 0.24 * mark,
          rx: 0.06,
          s: GraphiteMotion.mix(1.3, 1, mark),
        ),
        132,
      );
    });
  }

  // ── 2. Documents drop in, lock shuts, contents blur away ──────────────────

  void _onDevice(GraphitePen pen, double t, _Phone phone) {
    const List<(GraphiteDoc, double, double)> docs =
        <(GraphiteDoc, double, double)>[
          (GraphiteDoc.payment, 132, -122),
          (GraphiteDoc.id, 132, -66),
          (GraphiteDoc.passport, 290, 69),
        ];
    final double shut = GraphiteMotion.at(t, 2.78, 0.5);
    final Matrix4 base = phone.pose;

    for (int i = 0; i < docs.length; i++) {
      final (GraphiteDoc kind, double h, double y) = docs[i];
      final double land = GraphiteMotion.at(t, 0.15 + i * 0.3, 1.05);
      final double alpha = GraphiteMotion.at(t, 0.15 + i * 0.3, 0.45);
      pen.layer(
        alpha * (1 - shut * 0.35),
        (1 - land) * 10 + shut * 7,
        () => pen.doc(
          kind,
          base.clone()..multiply(
            graphitePose(
              y: GraphiteMotion.mix(y - 190, y, land),
              z: GraphiteMotion.mix(260, 5 + i * 5, land),
              rx: (1 - land) * -0.95,
            ),
          ),
          w: 204,
          h: h,
          light: (1 - land) * 1.4 + phone.light,
          lit: 0.15,
        ),
      );
    }

    final double show = GraphiteMotion.at(t, 1.85, 0.6);
    final double swing = GraphiteMotion.at(t, 2.3, 0.5, GraphiteMotion.inOut);
    final double drop = GraphiteMotion.spring(t - 2.72, period: 0.42);
    final double squash = 1 - 0.05 * math.sin(math.pi * shut);
    final Matrix4 front = base.clone()..translateByDouble(0, 0, 46, 1);
    pen.at(front, () => pen.glow(const Offset(0, -20), 130, frame.time, shut));
    pen.layer(show, (1 - show) * 12, () {
      pen.at(
        front,
        () => pen.padlock(
          const Offset(0, -30),
          GraphiteMotion.mix(1.75, 1.6, show) * squash,
          swing,
          drop,
        ),
      );
    });
  }

  // ── 3. Dates on a calendar fall into the phone as passes ──────────────────

  static const List<(GraphiteDoc, double, double)> _drops =
      <(GraphiteDoc, double, double)>[
        (GraphiteDoc.flight, 5, 0),
        (GraphiteDoc.train, 1, 1),
        (GraphiteDoc.film, 4, 2),
      ];

  static Offset _day(double col, double row) =>
      Offset(-84 + col * 28, -24 + row * 27);

  static double _rowY(int i) => -168 + i * 66;

  void _autoAdd(GraphitePen pen, double t, _Phone phone) {
    final double bob = frame.reduceMotion ? 0 : math.sin(frame.time * 1.1) * 4;
    final double arrive = GraphiteMotion.at(t, 0, 0.9);
    final double lift = GraphiteMotion.at(t, 3.35, 0.9, GraphiteMotion.inOut);
    final Matrix4 calendar = graphitePose(
      y: -112 + bob - lift * 90,
      z: 10 + (1 - arrive) * 80,
      rx: 0.92 - lift * 0.4,
      rz: math.sin(frame.time * 0.8) * 0.05,
    );

    // Rows first: the calendar hangs in front of the lying phone.
    for (int i = 0; i < _drops.length; i++) {
      final double start = 1.0 + i * 0.55;
      final double land = GraphiteMotion.spring(t - start - 0.72, damping: 0.8);
      if (t < start + 0.72) continue;
      final double lit = GraphiteMotion.at(t, 3.9 + i * 0.16, 0.6);
      _row(
        pen,
        phone.pose.clone()..translateByDouble(0, _rowY(i), 6, 1),
        _drops[i].$1,
        land,
        lit,
        t - start - 0.72,
      );
    }
    _addRow(pen, phone, t);

    pen.layer(arrive * (1 - lift), (1 - arrive) * 12 + lift * 14, () {
      const Rect r = Rect.fromLTWH(-116, -78, 232, 156);
      pen.slab(
        calendar,
        Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(22))),
        r,
        depth: 8,
        light: -0.3 + bob * 0.03,
      );
      pen.at(calendar, () {
        pen.bar(-92, -57, 74, 8, Graphite.mark);
        pen.dots(
          <Offset>[
            for (double row = 0; row < 4; row++)
              for (double col = 0; col < 7; col++) _day(col, row),
          ],
          5,
          Graphite.markQuiet,
        );
        for (int i = 0; i < _drops.length; i++) {
          final double on = GraphiteMotion.at(t, 0.65 + i * 0.55, 0.35);
          if (on <= 0) continue;
          pen.dot(
            _day(_drops[i].$2, _drops[i].$3),
            5 + on * 2.5,
            Color.lerp(Graphite.markQuiet, _white, on)!,
          );
        }
      });
    });

    // The dates themselves, crossing from one plane to the other.
    for (int i = 0; i < _drops.length; i++) {
      final double start = 1.0 + i * 0.55;
      final double go = GraphiteMotion.at(
        t,
        start,
        0.75,
        const Cubic(0.6, 0, 0.7, 0.9),
      );
      if (go <= 0 || go >= 1) continue;
      final Offset day = _day(_drops[i].$2, _drops[i].$3);
      for (int trail = 4; trail >= 0; trail--) {
        final double g = math.max(0, go - trail * 0.055);
        final Offset3 a = Offset3.of(calendar, day.dx, day.dy, 0);
        final Offset3 b = Offset3.of(phone.pose, -78, _rowY(i), 6);
        final Offset3 p = Offset3.lerp(a, b, g);
        pen.at(
          Matrix4.translationValues(p.x, p.y, p.z),
          () => pen.dot(
            Offset.zero,
            (6.5 - trail) * (1 + g * 0.2),
            _white.withValues(alpha: (1 - trail * 0.22)),
          ),
        );
      }
    }
  }

  void _row(
    GraphitePen pen,
    Matrix4 pose,
    GraphiteDoc kind,
    double land,
    double lit,
    double since,
  ) {
    final double open = land.clamp(0.0, 1.2);
    // Opens out of the dot that landed at its glyph.
    final double w = GraphiteMotion.mix(44, 204, open);
    final Rect r = Rect.fromLTWH(-102, -29, w, 58);
    final double ripple = (since / 0.7).clamp(0.0, 1.0);
    pen.at(pose, () {
      if (ripple < 1) {
        pen.canvas.drawCircle(
          const Offset(-72, 0),
          16 + ripple * 60,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * (1 - ripple)
            ..color = _white.withValues(alpha: 0.4 * (1 - ripple)),
        );
      }
    });
    pen.slab(
      pose,
      Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(18))),
      r,
      depth: 4,
      light: 0.2,
    );
    final double detail = GraphiteMotion.smoothstep(0.6, 1, open);
    pen.at(pose.clone()..translateByDouble(0, 0, 1, 1), () {
      pen.glyph(
        kind.glyph,
        const Offset(-72, 0),
        28,
        Color.lerp(const Color(0xFFB9B8BE), _white, lit)!,
      );
      pen.layer(detail, 0, () {
        pen.bar(-42, -13, 78, 7, Graphite.mark);
        pen.route(
          const Offset(-38, 10),
          const Offset(82, 10),
          0,
          lit,
          _white,
          n: 13,
          r: 1.5,
        );
      });
    });
  }

  /// Where the next ticket goes, added by hand from a photo or PDF.
  void _addRow(GraphitePen pen, _Phone phone, double t) {
    final double show = GraphiteMotion.at(t, 4.75, 0.7);
    if (show <= 0) return;
    pen.layer(show, (1 - show) * 10, () {
      pen.at(phone.pose.clone()..translateByDouble(0, _rowY(3), 8, 1), () {
        final double s = GraphiteMotion.mix(0.86, 1, show);
        pen.canvas.scale(s);
        pen.canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-102, -29, 204, 58),
            const Radius.circular(18),
          ),
          Paint()..color = _white,
        );
        pen.glyph(
          CupertinoIcons.photo_fill,
          const Offset(-38, 0),
          27,
          const Color(0xFF000000),
        );
        pen.glyph(
          CupertinoIcons.add,
          const Offset(0, 0),
          19,
          const Color(0xFF8E8E93),
        );
        pen.glyph(
          CupertinoIcons.doc_text_fill,
          const Offset(37, 0),
          27,
          const Color(0xFF000000),
        );
      });
    });
  }

  // ── 4. The gate rolls, the phone speaks up ────────────────────────────────

  void _live(GraphitePen pen, double t, _Phone phone) {
    final double enter = GraphiteMotion.at(t, 0, 0.9);
    final double fly = GraphiteMotion.at(
      t,
      0.5,
      5,
      const Cubic(0.35, 0, 0.3, 1),
    );
    final double roll = GraphiteMotion.at(t, 1.7, 0.65);
    final Matrix4 pass = phone.pose.clone()
      ..translateByDouble(0, 0, 16 + (1 - enter) * 60, 1);
    pen.layer(enter, (1 - enter) * 10, () {
      const Rect r = Rect.fromLTWH(-100, -148, 200, 290);
      pen.slab(
        pass,
        Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(24))),
        r,
        depth: 7,
        light: phone.light,
      );
      pen.at(pass.clone()..translateByDouble(0, 0, 1, 1), () {
        pen.label('BLR', const Offset(-80, -118), 25, _white);
        pen.label('DEL', const Offset(80, -118), 25, _white, align: 1);
        final Offset plane = pen.route(
          const Offset(-76, -62),
          const Offset(76, -62),
          24,
          fly * 0.62,
          _white,
        );
        final double f = fly * 0.62;
        pen.canvas.save();
        pen.canvas.translate(plane.dx, plane.dy);
        pen.canvas.rotate(-0.36 * math.cos(f * math.pi));
        pen.canvas.drawCircle(
          Offset.zero,
          17,
          Paint()..color = const Color(0xFF232226),
        );
        pen.glyph(CupertinoIcons.airplane, Offset.zero, 27, _white);
        pen.canvas.restore();

        pen.dots(
          <Offset>[for (double x = -82; x <= 82; x += 8.2) Offset(x, -26)],
          1.1,
          Graphite.markQuiet,
        );
        pen.label(
          'Gate',
          const Offset(-80, 2),
          14,
          const Color(0xFF8E8E93),
          weight: FontWeight.w500,
        );
        pen.bar(18, 0, 34, 5, Graphite.markQuiet);
        pen.bar(18, 22, 62, 8, Graphite.mark);
        pen.bar(18, 40, 46, 6, Graphite.markQuiet);
      });
    });
    _roll(
      pen,
      pass.clone()..translateByDouble(0, 0, 1, 1),
      const Offset(-80, 34),
      roll,
      enter,
    );

    final double pop = GraphiteMotion.spring(
      t - 2.6,
      damping: 0.68,
      period: 0.62,
    );
    if (t > 2.6) {
      final double a = GraphiteMotion.at(t, 2.6, 0.3);
      final double w = GraphiteMotion.mix(40, 280, pop);
      pen.layer(a, (1 - a) * 8, () {
        pen.at(
          graphitePose(
            x: GraphiteMotion.mix(-8, 2, pop),
            y: GraphiteMotion.mix(-138, -96, pop),
            z: GraphiteMotion.mix(20, 92, pop),
            ry: phone.ry * 0.45,
            rx: 0.06,
          ),
          () {
            final RRect pill = RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset.zero,
                width: w,
                height: GraphiteMotion.mix(30, 64, pop),
              ),
              const Radius.circular(32),
            );
            pen.canvas.drawRRect(
              pill.shift(const Offset(0, 16)),
              Paint()
                ..color = const Color(0xB3000000)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
            );
            pen.canvas.drawRRect(pill, Paint()..color = _white);
            final double inside = GraphiteMotion.at(t, 2.8, 0.45);
            pen.layer(inside, 0, () {
              pen.dot(const Offset(-110, 0), 20, const Color(0xFF000000));
              pen.glyph(
                CupertinoIcons.airplane,
                const Offset(-110, 0),
                23,
                _white,
              );
              pen.label(
                'Gate changed to 24',
                const Offset(-80, -9),
                17,
                const Color(0xFF000000),
              );
              pen.label(
                'Bengaluru to Delhi',
                const Offset(-80, 12),
                14,
                const Color(0xFF6E6E73),
                weight: FontWeight.w500,
              );
            });
          },
        );
      });
    }
  }

  /// A digit change the way iOS does it: old slides up and out of focus, new
  /// rises into focus.
  void _roll(GraphitePen pen, Matrix4 pose, Offset p, double v, double alpha) {
    const double size = 44;
    void digits(String text, double a, double blur, double dy) => pen.layer(
      a * alpha,
      blur + (1 - alpha) * 12,
      () => pen.at(
        pose,
        () => pen.label(text, p + Offset(0, dy * size * 0.6), size, _white),
      ),
    );
    digits('12', 1 - GraphiteMotion.smoothstep(0, 0.6, v), v * 10, -v);
    digits('24', GraphiteMotion.smoothstep(0.2, 0.9, v), (1 - v) * 10, 1 - v);
  }

  // ── 5. A mess becomes a stack, and the past leaves it ─────────────────────

  void _order(GraphitePen pen, double t) {
    const List<(GraphiteDoc, GraphiteBrand?)> passes =
        <(GraphiteDoc, GraphiteBrand?)>[
          (GraphiteDoc.flight, GraphiteBrand.emirates),
          (GraphiteDoc.film, GraphiteBrand.district),
          (GraphiteDoc.film, GraphiteBrand.bookMyShow),
          (GraphiteDoc.flight, GraphiteBrand.indigo),
          (GraphiteDoc.train, null),
          (GraphiteDoc.bus, null),
        ];
    const List<List<double>> mess = <List<double>>[
      // x, y, z, rx, ry, rz
      <double>[-74, 72, 40, 0.5, 0.5, -0.5],
      <double>[82, -8, 10, -0.5, -0.7, 0.42],
      <double>[-80, -62, -60, 0.6, 0.6, 0.34],
      <double>[60, -92, -110, 0.3, -0.5, -0.3],
      <double>[60, 118, -90, -0.6, 0.4, 0.22],
      <double>[0, 0, -190, 0.2, 0.2, -0.6],
    ];
    // How many past trips have left the front of the stack.
    final double gone =
        GraphiteMotion.at(t, 3.2, 1, GraphiteMotion.inOut) +
        GraphiteMotion.at(t, 5.0, 1, GraphiteMotion.inOut);
    final double drift = frame.reduceMotion ? 0 : frame.time;

    // The page light takes after whichever pass is in front.
    Color front(Color Function(GraphiteBrand) of) => Color.lerp(
      of(passes[gone.floor()].$2!),
      of(passes[gone.ceil()].$2!),
      gone % 1,
    )!;
    pen.glow(
      const Offset(0, 70),
      210,
      frame.time,
      GraphiteMotion.at(t, 1.6, 0.9) * 0.8,
      first: front((GraphiteBrand b) => b.glow),
      second: front((GraphiteBrand b) => b.foil),
    );
    for (int i = passes.length - 1; i >= 0; i--) {
      final double tidy = GraphiteMotion.spring(
        t - 0.95 - i * 0.07,
        damping: 0.82,
        period: 0.95,
      );
      final double place = i - gone;
      final double left = (-place).clamp(0.0, 1.0);
      final double j = math.max(0, place);
      final List<double> m = mess[i];
      final double wobble = math.sin(drift * 0.9 + i * 1.7) * 0.05;
      double to(double from, double target) =>
          GraphiteMotion.mix(from, target, tidy);
      final double back = 1 - GraphiteMotion.smoothstep(3.2, 4.6, j);
      pen.layer(
        GraphiteMotion.mix(1, back, tidy.clamp(0, 1)) *
            (1 - GraphiteMotion.smoothstep(0.35, 1, left)),
        left * 14 + math.max(0, j - 2.4) * 1.8 * tidy.clamp(0, 1),
        () => pen.doc(
          passes[i].$1,
          graphitePose(
            x: to(m[0], -left * 60),
            y: to(m[1], 66 - j * 50 + left * 150),
            z: to(m[2], -j * 58 + left * 90),
            rx: to(m[3] + wobble, 0.1 - left * 0.5),
            ry: to(m[4] + wobble, math.sin(drift * 0.8) * 0.07 + left * 0.4),
            rz: to(m[5], -left * 0.22),
          ),
          w: 286,
          h: 178,
          light: to(m[4], math.sin(drift * 0.8 - j * 0.5) * 0.7),
          lit:
              GraphiteMotion.at(t, 1.6, 0.5) *
              GraphiteMotion.smoothstep(0.6, 0, j) *
              (1 - left),
          brand: passes[i].$2,
          // Colour arrives with order: graphite while it is a mess, then each
          // pass takes its finish as it lands, front to back.
          tint: GraphiteMotion.at(t, 1.35 + i * 0.13, 0.9),
        ),
      );
    }
  }

  // ── 6. A full turn of the ring, then the check ────────────────────────────

  void _ready(GraphitePen pen, double t) {
    const int n = 72;
    const double radius = 138;
    final double sweep = GraphiteMotion.at(
      t,
      0.5,
      1.9,
      const Cubic(0.45, 0.05, 0.35, 1),
    );
    final double settle = GraphiteMotion.at(t, 2.2, 1.1);
    final double done = GraphiteMotion.at(t, 2.45, 0.7);
    final double dots = GraphiteMotion.at(t, 3.1, 1.1, GraphiteMotion.inOut);
    // The head-turn of face enrolment: the ring leans toward the part being
    // filled, then comes level.
    final double lean = 0.5 * (1 - settle) * GraphiteMotion.at(t, 0, 0.6);
    final double head = -math.pi / 2 + sweep * math.pi * 2;
    final double rest = frame.reduceMotion
        ? 0
        : math.sin(frame.time * 0.8) * 0.12 * settle;
    final Matrix4 tilt = graphitePose(
      y: 6,
      rx: -math.sin(head) * lean,
      ry: math.cos(head) * lean + rest,
    );

    pen.glow(const Offset(0, 6), 190, frame.time, 0.35 + done * 0.6);
    pen.at(tilt, () {
      for (int i = 0; i < n; i++) {
        final double f = i / n;
        final double a = -math.pi / 2 + f * math.pi * 2;
        final double lit = GraphiteMotion.smoothstep(0, 0.05, sweep * 1.2 - f);
        final double crest =
            lit * (1 - GraphiteMotion.smoothstep(0, 0.16, sweep * 1.2 - f));
        final double pulse = math.sin(math.pi * done) * 7;
        final double length = GraphiteMotion.mix(15 + crest * 11, 0.1, dots);
        final double r = radius + pulse;
        final Offset u = Offset(math.cos(a), math.sin(a));
        pen.canvas.drawLine(
          u * r,
          u * (r + length),
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = GraphiteMotion.mix(3.4, 3.8, dots)
            ..color = Color.lerp(
              const Color(0xFF38373C),
              Color.lerp(_white, const Color(0xFF77767D), dots),
              lit,
            )!,
        );
      }
    });

    // One coin: the Docket mark on the way in, the check on the way out.
    final double flip = GraphiteMotion.at(t, 2.35, 0.75, GraphiteMotion.inOut);
    final double show = GraphiteMotion.at(t, 0, 0.8);
    if (flip < 0.5) {
      pen.layer(show, (1 - show) * 12, () {
        pen.docketMark(
          graphitePose(
            y: 6,
            z: 30,
            rx: -math.sin(head) * lean * 0.9,
            ry: math.cos(head) * lean * 0.9 + flip * math.pi,
          ),
          92,
        );
      });
    } else {
      final double k = GraphiteMotion.spring(
        t - 2.72,
        damping: 0.62,
        period: 0.6,
      );
      pen.at(
        graphitePose(
          y: 6,
          z: 30,
          ry: (flip - 1) * math.pi + rest,
          s: GraphiteMotion.mix(0.8, 1, k),
        ),
        () => pen.check(
          Offset.zero,
          1.65,
          GraphiteMotion.at(t, 2.68, 0.6, GraphiteMotion.inOut),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(GraphiteStagePainter old) =>
      old.region != region || old.frame != frame;
}

/// A point in stage space.
class Offset3 {
  const Offset3(this.x, this.y, this.z);

  factory Offset3.of(Matrix4 m, double x, double y, double z) {
    final List<double> s = m.storage;
    return Offset3(
      s[0] * x + s[4] * y + s[8] * z + s[12],
      s[1] * x + s[5] * y + s[9] * z + s[13],
      s[2] * x + s[6] * y + s[10] * z + s[14],
    );
  }

  static Offset3 lerp(Offset3 a, Offset3 b, double t) => Offset3(
    GraphiteMotion.mix(a.x, b.x, t),
    GraphiteMotion.mix(a.y, b.y, t),
    GraphiteMotion.mix(a.z, b.z, t),
  );

  final double x;
  final double y;
  final double z;
}

class _Phone {
  const _Phone({
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.rx = 0,
    this.ry = 0,
    this.rz = 0,
    this.alpha = 1,
    this.light = 0,
  });

  static _Phone lerp(_Phone a, _Phone b, double t) {
    double m(double p, double q) => GraphiteMotion.mix(p, q, t);
    return _Phone(
      x: m(a.x, b.x),
      y: m(a.y, b.y),
      z: m(a.z, b.z),
      rx: m(a.rx, b.rx),
      ry: m(a.ry, b.ry),
      rz: m(a.rz, b.rz),
      alpha: m(a.alpha, b.alpha),
      light: m(a.light, b.light),
    );
  }

  final double x, y, z, rx, ry, rz, alpha, light;

  Matrix4 get pose => graphitePose(x: x, y: y, z: z, rx: rx, ry: ry, rz: rz);
}
