import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../onboarding/presentation/graphite/graphite_motion.dart';

/// What the passport on stage is acting out.
enum PassportBeat {
  /// A scan line reads the photo page and its details light up.
  start,

  /// One field of the photo page is being asked for.
  field,

  /// The phone rises onto the cover and settles, again and again.
  chipWaiting,
  chipDone,
  chipFailed,

  /// Every field is filled in.
  review,
}

/// The parts of the photo page a step can point at.
enum PassportMark { name, number, nationality, dateOfBirth, sex, expiry }

/// Flat graphite: objects seen straight on, set apart by tone and overlap
/// rather than perspective, the way a system setup sheet draws them.
abstract final class PassportInk {
  static const Color page = Color(0xFF000000);
  static const Color white = Color(0xFFFFFFFF);
  static const Color faceHi = Color(0xFF242427);
  static const Color faceLo = Color(0xFF19191C);
  static const Color band = Color(0xFF2E2E32);
  static const Color hairline = Color(0x14FFFFFF);
  static const Color well = Color(0xFF2C2C30);
  static const Color quiet = Color(0xFF3B3B3F);
  static const Color mark = Color(0xFF5A5A5F);
}

/// Everything the stage shows, eased toward where the current beat wants it.
/// Large things settle without overshoot; nothing ever jumps.
class PassportStage {
  PassportBeat _beat = PassportBeat.start;
  PassportMark? focus;
  bool reduceMotion = false;

  double time = 0;
  double _beatStart = 0;

  /// The first dissolve in, 0 to 1.
  double reveal = 0;

  PassportBeat get beat => _beat;

  /// Seconds since the current beat began. Reduced motion sees the end.
  double get elapsed => reduceMotion ? 60 : math.max(0, time - _beatStart);

  /// Notified whenever [show] changes beat or focus so a paused clock wakes up.
  VoidCallback? onWake;

  bool get isSettled {
    if (!_primed || reveal < 0.999) return false;
    if (!reduceMotion && _beat == PassportBeat.chipWaiting) return false;
    if (!reduceMotion && _beat == PassportBeat.start && elapsed < 2.4) {
      return false;
    }
    if (!reduceMotion && _beat == PassportBeat.chipDone && elapsed < 0.8) {
      return false;
    }
    bool near(double a, double b) => (a - b).abs() < 0.002;
    if (!near(page, !_chip && cover < 0.15 ? 1 : 0)) return false;
    if (!near(cover, _chip && page < 0.15 ? 1 : 0)) return false;
    if (!near(pageScale, _beat == PassportBeat.review ? 0.74 : 1)) return false;
    if (!near(pageY, _beat == PassportBeat.review ? -8 : 0)) return false;
    final double phoneTarget = switch (_beat) {
      PassportBeat.chipWaiting || PassportBeat.chipDone => 0,
      _ => 1,
    };
    if (!near(phone, phoneTarget)) return false;
    if (!near(screenGlow, 0)) return false;
    if (_beat != PassportBeat.chipDone && !near(check, 0)) return false;
    final double chipTarget = switch (_beat) {
      PassportBeat.chipDone || PassportBeat.chipFailed => 1,
      _ => 0,
    };
    if (!near(chipLit, chipTarget)) return false;
    if (!near(scanned, _beat == PassportBeat.start ? 1 : 0)) return false;
    for (final PassportMark m in PassportMark.values) {
      final double target = switch (_beat) {
        PassportBeat.review => 1,
        PassportBeat.field => focus == m ? 1 : 0,
        PassportBeat.start => sweepPast(_Layout.fieldY(m)) * 0.85,
        _ => 0,
      };
      if (!near(marks[m]!, target)) return false;
    }
    return true;
  }

  void show(PassportBeat beat, {PassportMark? focus}) {
    final bool changed = beat != _beat || focus != this.focus;
    if (beat != _beat) {
      _beat = beat;
      _beatStart = time;
    }
    this.focus = focus;
    if (changed) onWake?.call();
  }

  bool get _chip =>
      _beat == PassportBeat.chipWaiting ||
      _beat == PassportBeat.chipDone ||
      _beat == PassportBeat.chipFailed;

  // Eased channels.
  double page = 1;
  double cover = 0;
  double pageScale = 1;
  double pageY = 0;

  /// 0 resting on the cover, 1 out of sight below it.
  double phone = 1;
  double screenGlow = 0;
  double check = 0;
  double chipLit = 0;
  double scanned = 1;
  final Map<PassportMark, double> marks = <PassportMark, double>{
    for (final PassportMark m in PassportMark.values) m: 0,
  };

  bool _primed = false;

  /// Moves the clock to [now] and every channel a step toward its target.
  void advance(double now) {
    final double dt = _primed ? (now - time).clamp(0.0, 0.1) : 0;
    time = now;
    final double e = elapsed;

    double ease(double from, double to, double rate) {
      if (!_primed || reduceMotion) return to;
      return to + (from - to) * math.exp(-rate * dt);
    }

    // One object at a time: the outgoing one is mostly gone before the next
    // starts to arrive, so two never blur into each other.
    page = ease(page, !_chip && cover < 0.15 ? 1 : 0, _chip ? 9 : 6);
    cover = ease(cover, _chip && page < 0.15 ? 1 : 0, _chip ? 6 : 9);
    pageScale = ease(pageScale, _beat == PassportBeat.review ? 0.74 : 1, 5);
    pageY = ease(pageY, _beat == PassportBeat.review ? -8 : 0, 5);

    // Rises, rests, sinks away and comes back: how to hold it, shown on a
    // loop until the chip answers.
    final double c = e % 5;
    final double demo =
        1 -
        GraphiteMotion.at(c, 0.35, 0.95, GraphiteMotion.inOut) +
        GraphiteMotion.at(c, 3.6, 0.85, GraphiteMotion.inOut);
    phone = ease(phone, switch (_beat) {
      PassportBeat.chipWaiting => reduceMotion ? 0 : demo,
      PassportBeat.chipDone => 0,
      _ => 1,
    }, 9);
    screenGlow = ease(
      screenGlow,
      _beat == PassportBeat.chipWaiting && phone < 0.05 ? 1 : 0,
      4,
    );
    check = _beat == PassportBeat.chipDone
        ? GraphiteMotion.at(e, 0.15, 0.6)
        : ease(check, 0, 8);
    chipLit = ease(chipLit, switch (_beat) {
      PassportBeat.chipDone || PassportBeat.chipFailed => 1,
      _ => 0,
    }, 6);

    scanned = ease(scanned, _beat == PassportBeat.start ? 1 : 0, 4);
    for (final PassportMark m in PassportMark.values) {
      final double target = switch (_beat) {
        PassportBeat.review => 1,
        PassportBeat.field => focus == m ? 1 : 0,
        // The scan reads each detail as the line passes it.
        PassportBeat.start => sweepPast(_Layout.fieldY(m)) * 0.85,
        _ => 0,
      };
      marks[m] = ease(marks[m]!, target, 8);
    }
    _primed = true;
  }

  /// Where the scan line is on the page, as a fraction of its height.
  double get sweep => reduceMotion
      ? 1.2
      : _beat == PassportBeat.start
      ? GraphiteMotion.mix(
          -0.1,
          1.15,
          GraphiteMotion.at(elapsed, 0.6, 1.6, GraphiteMotion.inOut),
        )
      : 1.2;

  /// 0 before the scan line reaches [y] (a fraction of the page), 1 after.
  double sweepPast(double y) =>
      GraphiteMotion.smoothstep(y - 0.02, y + 0.06, sweep);
}

/// The photo page's layout, in units where the page is 300 by 204.
abstract final class _Layout {
  static const Size size = Size(300, 204);

  /// x, y and width of each field's value.
  static const Map<PassportMark, (double, double, double)> fields =
      <PassportMark, (double, double, double)>{
        PassportMark.number: (214, 12, 72),
        PassportMark.name: (102, 50, 150),
        PassportMark.nationality: (102, 78, 48),
        PassportMark.sex: (190, 78, 14),
        PassportMark.dateOfBirth: (102, 106, 80),
        PassportMark.expiry: (102, 134, 80),
      };

  /// Where each field sits in the machine-readable lines: row, first, last.
  static const Map<PassportMark, (int, int, int)> mrz =
      <PassportMark, (int, int, int)>{
        PassportMark.name: (0, 5, 26),
        PassportMark.number: (1, 0, 9),
        PassportMark.nationality: (1, 10, 12),
        PassportMark.dateOfBirth: (1, 13, 19),
        PassportMark.sex: (1, 20, 20),
        PassportMark.expiry: (1, 21, 27),
      };

  static const List<double> mrzRows = <double>[170, 186];
  static const int columns = 40;

  static double fieldY(PassportMark m) => fields[m]!.$2 / size.height;
}

/// Draws the [PassportStage] above the words. Whatever runs past the bottom
/// sinks into the black, like the phone in a card reader sheet.
class PassportStagePainter extends CustomPainter {
  PassportStagePainter({
    required this.stage,
    required this.region,
    required super.repaint,
  });

  final PassportStage stage;
  final Rect region;

  static const double designWidth = 420;
  static const double designHeight = 290;

  @override
  void paint(Canvas canvas, Size size) {
    if (region.height < 80) return;
    final double scale = math.min(
      region.width / designWidth,
      region.height / designHeight,
    );
    // Room runs out as the keyboard rises; the picture gives way first.
    final double room = GraphiteMotion.smoothstep(80, 150, region.height);
    final double intro = GraphiteMotion.out.transform(stage.reveal) * room;
    if (intro <= 0.004) return;

    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, size.width, region.bottom));
    canvas.translate(region.center.dx, region.center.dy);
    canvas.scale(scale);
    _group(canvas, intro, (1 - intro) * 14 * scale, () {
      if (stage.page > 0.004) {
        _group(
          canvas,
          stage.page,
          (1 - stage.page) * 12 * scale,
          () => _settle(canvas, stage.page, () => _photoPage(canvas)),
        );
      }
      if (stage.cover > 0.004) {
        _group(
          canvas,
          stage.cover,
          (1 - stage.cover) * 12 * scale,
          () => _settle(canvas, stage.cover, () => _chip(canvas)),
        );
      }
    });
    canvas.restore();

    // The sink: the bottom of the stage fades into the page.
    final double fade = 90 * scale;
    final Rect sink = Rect.fromLTRB(
      0,
      region.bottom - fade,
      size.width,
      region.bottom + 1,
    );
    canvas.drawRect(
      sink,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x00000000), Color(0xFF000000)],
        ).createShader(sink),
    );
  }

  /// Out of focus is also slightly small: an object settles into place as it
  /// sharpens, and recedes as it goes.
  static void _settle(Canvas canvas, double amount, VoidCallback draw) {
    final double s = 0.94 + 0.06 * GraphiteMotion.out.transform(amount);
    canvas.save();
    canvas.scale(s);
    draw();
    canvas.restore();
  }

  /// Draws through a group opacity and blur, the dissolve everything enters
  /// and leaves with. Flat, so the blur always lands where it should.
  static void _group(
    Canvas canvas,
    double alpha,
    double blur,
    VoidCallback draw,
  ) {
    if (alpha >= 0.996 && blur < 0.3) {
      draw();
      return;
    }
    final Paint paint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0));
    if (blur >= 0.3) {
      paint.imageFilter = ui.ImageFilter.blur(
        sigmaX: blur,
        sigmaY: blur,
        tileMode: TileMode.decal,
      );
    }
    canvas.saveLayer(null, paint);
    draw();
    canvas.restore();
  }

  // ── Shared marks ──────────────────────────────────────────────────────────

  static final Map<Object, TextPainter> _text = <Object, TextPainter>{};

  static void _glyph(
    Canvas canvas,
    IconData icon,
    Offset c,
    double size,
    Color color,
  ) {
    final TextPainter p = _text.putIfAbsent(
      (icon.codePoint, size, color.toARGB32()),
      () => TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            height: 1,
            color: color,
          ),
        ),
      )..layout(),
    );
    p.paint(canvas, c - Offset(p.width / 2, p.height / 2));
  }

  /// A word set in spaced capitals, the way documents print their headings.
  static void _caps(Canvas canvas, String text, Offset c, Color color) {
    final TextPainter p = _text.putIfAbsent(
      (text, color.toARGB32()),
      () => TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: text,
          style: AppFonts.ui(
            fontSize: 8.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 2.6,
            height: 1,
            color: color,
          ),
        ),
      )..layout(),
    );
    // Trailing letter spacing would push it off centre.
    p.paint(canvas, c - Offset(p.width / 2 - 1.3, p.height / 2));
  }

  static void _bar(
    Canvas canvas,
    double x,
    double y,
    double w,
    double h,
    Color c,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(h / 2),
      ),
      Paint()..color = c,
    );
  }

  /// The chip logo every e-passport carries: a rounded slot around a dot.
  static void _chipSymbol(Canvas canvas, Offset c, double s, Color color) {
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * s
      ..color = color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 30 * s, height: 18 * s),
        Radius.circular(3 * s),
      ),
      line,
    );
    canvas.drawCircle(c, 4.5 * s, line);
  }

  /// A face with a soft fall of light, a hairline edge and a shadow below.
  static void _face(Canvas canvas, RRect r, {Color? hi, Color? lo}) {
    canvas.drawRRect(
      r.shift(const Offset(0, 10)),
      Paint()
        ..color = const Color(0x99000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[hi ?? PassportInk.faceHi, lo ?? PassportInk.faceLo],
        ).createShader(r.outerRect),
    );
    canvas.drawRRect(
      r.deflate(0.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = PassportInk.hairline,
    );
  }

  // ── The photo page ────────────────────────────────────────────────────────

  void _photoPage(Canvas canvas) {
    const Size s = _Layout.size;
    canvas.save();
    canvas.translate(0, stage.pageY);
    canvas.scale(stage.pageScale);
    canvas.translate(-s.width / 2, -s.height / 2);
    final RRect r = RRect.fromRectAndRadius(
      Offset.zero & s,
      const Radius.circular(12),
    );
    _face(canvas, r);
    canvas.save();
    canvas.clipRRect(r);

    // Heading band, like the stripe across the back of a card.
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 300, 30),
      Paint()..color = PassportInk.band,
    );
    _caps(canvas, 'PASSPORT', const Offset(52, 15), PassportInk.mark);

    // Photograph.
    const Rect photo = Rect.fromLTWH(14, 44, 74, 96);
    canvas.drawRRect(
      RRect.fromRectAndRadius(photo, const Radius.circular(8)),
      Paint()..color = PassportInk.well,
    );
    _glyph(
      canvas,
      CupertinoIcons.person_fill,
      photo.center + const Offset(0, 9),
      58,
      PassportInk.quiet,
    );

    // Details: a label above each value. Values are bars, never invented
    // data; the one being asked for turns white.
    for (final MapEntry<PassportMark, (double, double, double)> f
        in _Layout.fields.entries) {
      final (double x, double y, double w) = f.value;
      final double on = stage.marks[f.key]!;
      if (f.key != PassportMark.number) {
        _bar(canvas, x, y - 9, math.min(w, 32), 2.5, PassportInk.quiet);
      }
      _bar(
        canvas,
        x,
        y,
        w,
        6,
        Color.lerp(PassportInk.mark, PassportInk.white, on)!,
      );
    }

    // The machine-readable lines, as dots.
    canvas.drawRect(
      const Rect.fromLTWH(0, 156, 300, 48),
      Paint()..color = const Color(0x0DFFFFFF),
    );
    final List<Offset> quiet = <Offset>[];
    final List<Offset> lit = <Offset>[];
    for (int row = 0; row < 2; row++) {
      final double y = _Layout.mrzRows[row];
      final double swept = stage.sweepPast(y / s.height) * stage.scanned;
      for (int i = 0; i < _Layout.columns; i++) {
        double on = swept;
        for (final MapEntry<PassportMark, (int, int, int)> m
            in _Layout.mrz.entries) {
          final (int rr, int a, int b) = m.value;
          if (rr == row && i >= a && i <= b) {
            on = math.max(on, stage.marks[m.key]!);
          }
        }
        (on > 0.5 ? lit : quiet).add(Offset(18 + i * 6.75, y));
      }
    }
    final Paint dots = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    canvas.drawPoints(
      ui.PointMode.points,
      quiet,
      dots..color = PassportInk.quiet,
    );
    canvas.drawPoints(
      ui.PointMode.points,
      lit,
      dots..color = PassportInk.white,
    );

    // The scan line, with a short wash of light behind it.
    final double y = stage.sweep * s.height;
    if (stage.beat == PassportBeat.start && y > -4 && y < s.height + 4) {
      final Rect wash = Rect.fromLTRB(0, y - 40, 300, y);
      canvas.drawRect(
        wash,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0x00FFFFFF), Color(0x1AFFFFFF)],
          ).createShader(wash),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, y - 0.75, 300, 1.5),
        Paint()..color = const Color(0xE6FFFFFF),
      );
    }
    canvas.restore();
    canvas.restore();
  }

  // ── The chip ──────────────────────────────────────────────────────────────

  static const Size _coverSize = Size(156, 220);
  static const double _coverY = -20;
  static const Size _phoneSize = Size(150, 304);

  void _chip(Canvas canvas) {
    final Rect cover = Rect.fromCenter(
      center: const Offset(0, _coverY),
      width: _coverSize.width,
      height: _coverSize.height,
    );
    final RRect r = RRect.fromRectAndRadius(cover, const Radius.circular(12));
    _face(canvas, r, hi: const Color(0xFF232327), lo: const Color(0xFF17171A));
    canvas.save();
    canvas.clipRRect(r);
    // The spine, where the booklet folds.
    canvas.drawRect(
      Rect.fromLTWH(cover.left, cover.top, 9, cover.height),
      Paint()..color = const Color(0x33000000),
    );
    _caps(canvas, 'PASSPORT', Offset(4.5, cover.top + 34), PassportInk.mark);
    final Offset emblem = Offset(4.5, cover.top + 92);
    canvas.drawCircle(
      emblem,
      30,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = PassportInk.quiet,
    );
    _glyph(canvas, CupertinoIcons.globe, emblem, 40, PassportInk.quiet);
    _chipSymbol(
      canvas,
      Offset(4.5, cover.bottom - 34),
      1,
      Color.lerp(PassportInk.mark, PassportInk.white, stage.chipLit)!,
    );
    canvas.restore();

    // The phone comes up from below and rests over the chip.
    final double restTop = cover.bottom - 112;
    final double top = restTop + stage.phone * 300;
    if (stage.phone < 0.999) _phone(canvas, top);
  }

  void _phone(Canvas canvas, double top) {
    final Rect body = Rect.fromLTWH(
      -_phoneSize.width / 2,
      top,
      _phoneSize.width,
      _phoneSize.height,
    );
    final RRect outer = RRect.fromRectAndRadius(
      body,
      const Radius.circular(30),
    );
    canvas.drawRRect(
      outer.shift(const Offset(0, -6)),
      Paint()
        ..color = const Color(0xB3000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas.drawRRect(outer, Paint()..color = const Color(0xFF0B0B0D));
    canvas.drawRRect(
      outer.deflate(1.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = const Color(0xFF3A3A3E),
    );
    final RRect screen = RRect.fromRectAndRadius(
      body.deflate(6),
      const Radius.circular(24),
    );
    canvas.drawRRect(
      screen,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF1E1E21), Color(0xFF111113)],
        ).createShader(screen.outerRect),
    );
    // A slow breath of light while it waits for the chip.
    if (stage.screenGlow > 0.004) {
      final double breath =
          0.5 + 0.5 * math.sin(stage.time * 2.2 - math.pi / 2);
      final Offset c = Offset(0, top + 92);
      canvas.drawCircle(
        c,
        64,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              PassportInk.white.withValues(
                alpha: (0.05 + breath * 0.07) * stage.screenGlow,
              ),
              PassportInk.white.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: 64)),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, top + 20), width: 44, height: 13),
        const Radius.circular(6.5),
      ),
      Paint()..color = const Color(0xFF000000),
    );
    if (stage.check > 0) _check(canvas, Offset(0, top + 88), stage.check);
  }

  static void _check(Canvas canvas, Offset c, double progress) {
    final Path path = Path()
      ..moveTo(c.dx - 22, c.dy + 1)
      ..lineTo(c.dx - 7, c.dy + 16)
      ..lineTo(c.dx + 23, c.dy - 16);
    final ui.PathMetric m = path.computeMetrics().first;
    canvas.drawPath(
      m.extractPath(0, m.length * progress),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = PassportInk.white,
    );
  }

  @override
  bool shouldRepaint(PassportStagePainter old) =>
      old.stage != stage || old.region != region;
}
