import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import '../../../../core/theme/app_theme.dart';
import 'docket_mark_geometry.dart';
import 'graphite_brands.dart';

/// The material set: near-black graphite with hairline edges, a sheen whose
/// hue drifts as it catches the light, and solid white kept for the one thing
/// each scene wants you to look at.
abstract final class Graphite {
  static const Color page = Color(0xFF000000);
  static const Color title = Color(0xFFFFFFFF);
  static const Color body = Color(0xFF98989D);

  static const Color bodyLo = Color(0xFF19181B);
  static const Color bodyHi = Color(0xFF2A292E);
  static const Color edgeHi = Color(0xFF5B5A61);
  static const Color edgeLo = Color(0xFF2C2B30);
  static const Color side = Color(0xFF0F0F11);
  static const Color mark = Color(0xFF6E6D74);
  static const Color markQuiet = Color(0xFF45444A);

  static const Color violet = Color(0xFF7A3FA0);
  static const Color amber = Color(0xFFB8752E);
}

enum GraphiteDoc { passport, id, payment, flight, train, film, bus }

extension GraphiteDocGlyph on GraphiteDoc {
  IconData get glyph => switch (this) {
    GraphiteDoc.passport => CupertinoIcons.globe,
    GraphiteDoc.id => CupertinoIcons.person_fill,
    GraphiteDoc.payment => CupertinoIcons.creditcard_fill,
    GraphiteDoc.flight => CupertinoIcons.airplane,
    GraphiteDoc.train => CupertinoIcons.tram_fill,
    GraphiteDoc.film => CupertinoIcons.film_fill,
    GraphiteDoc.bus => CupertinoIcons.bus,
  };
}

/// Pose in stage space: x right, y down, z toward the viewer.
Matrix4 graphitePose({
  double x = 0,
  double y = 0,
  double z = 0,
  double rx = 0,
  double ry = 0,
  double rz = 0,
  double s = 1,
}) => Matrix4.translationValues(x, y, z)
  ..rotateX(rx)
  ..rotateY(ry)
  ..rotateZ(rz)
  ..scaleByDouble(s, s, s, 1);

/// Drawing primitives shared by the scenes. All sizes are stage units, where
/// the stage is 402 wide.
class GraphitePen {
  GraphitePen(
    this.canvas, {
    required this.view,
    required this.origin,
    required this.scale,
  });

  /// Swapped for a recorder while [dissolve] draws.
  Canvas canvas;

  /// The visible stage in widget coordinates, with where its centre and unit
  /// sit in them.
  final Rect view;
  final Offset origin;
  final double scale;

  /// The camera every pose is seen through. It is applied per object rather
  /// than to the canvas, so [layer] always blurs in flat screen space: an
  /// image filter under a perspective transform is not reliable.
  Matrix4 camera = Matrix4.identity()..setEntry(3, 2, -1 / 900);

  double _ambient = 0;

  /// Do not open a blurred [layer] inside [draw]; wrap this call instead.
  void at(Matrix4 pose, VoidCallback draw) {
    canvas.save();
    canvas.transform(camera.multiplied(pose).storage);
    draw();
    canvas.restore();
  }

  /// Draws through a group opacity and a gaussian blur. This is the dissolve
  /// every element in the flow enters and leaves with.
  ///
  /// Nested blurs only add what the enclosing one does not already cover.
  /// Besides being right (variances add), it stops a page dissolve from
  /// stacking a blur pass per card, which costs frames on device.
  void layer(double alpha, double blur, VoidCallback draw) {
    if (alpha <= 0.004) return;
    double sigma = math.sqrt(math.max(0, blur * blur - _ambient * _ambient));
    if (sigma < 0.4) sigma = 0;
    if (alpha >= 0.996 && sigma == 0) {
      draw();
      return;
    }
    final double outer = _ambient;
    _ambient = math.max(outer, blur);
    final Paint paint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0));
    if (sigma > 0) {
      paint.imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.decal,
      );
    }
    canvas.saveLayer(null, paint);
    draw();
    canvas.restore();
    _ambient = outer;
  }

  /// A [layer] for a whole scene. Once it is blurred enough to hide the
  /// difference, the scene is drawn at one pixel per point and blurred from
  /// there: full resolution detail that nobody can see is what makes a page
  /// turn miss frames on device.
  void dissolve(double alpha, double blur, VoidCallback draw) {
    if (blur * scale < 1.5 || blur <= _ambient || alpha <= 0.004) {
      layer(alpha, blur, draw);
      return;
    }
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas screen = canvas;
    final double outer = _ambient;
    canvas = Canvas(recorder)
      ..translate(origin.dx - view.left, origin.dy - view.top)
      ..scale(scale);
    _ambient = math.max(outer, blur);
    draw();
    canvas = screen;
    _ambient = outer;
    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = picture.toImageSync(
      view.width.ceil(),
      view.height.ceil(),
    );
    picture.dispose();
    canvas
      ..save()
      ..scale(1 / scale)
      ..translate(-origin.dx, -origin.dy)
      ..drawImage(
        image,
        view.topLeft,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0))
          ..filterQuality = FilterQuality.low
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: blur * scale,
            sigmaY: blur * scale,
            tileMode: TileMode.decal,
          ),
      )
      ..restore();
    // The recorded draw keeps its own reference.
    image.dispose();
  }

  // ── Light ────────────────────────────────────────────────────────────────

  /// Two slow blobs, violet and amber unless a brand lends its colours.
  void glow(
    Offset c,
    double r,
    double time,
    double alpha, {
    Color first = Graphite.violet,
    Color second = Graphite.amber,
  }) {
    if (alpha <= 0.004) return;
    void blob(Color color, double phase, double a) {
      final Offset p =
          c +
          Offset(
            math.cos(time * 0.7 + phase) * r * 0.32,
            math.sin(time * 0.9 + phase) * r * 0.26,
          );
      final Rect rect = Rect.fromCircle(center: p, radius: r);
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              color.withValues(alpha: a * alpha),
              color.withValues(alpha: a * alpha * 0.36),
              color.withValues(alpha: 0),
            ],
            stops: const <double>[0, 0.45, 1],
          ).createShader(rect),
      );
    }

    blob(first, 0, 0.5);
    blob(second, math.pi, 0.34);
  }

  static Color _sheenHue(double light) {
    const List<Color> hues = <Color>[
      Color(0xFF6C6878),
      Color(0xFF66706C),
      Color(0xFF75706A),
      Color(0xFF6C6878),
    ];
    final double f = (light * 0.5 + 0.5).clamp(0.0, 0.999) * 3;
    return Color.lerp(hues[f.floor()], hues[f.floor() + 1], f % 1)!;
  }

  /// Horizontal metal band; [light] from -1 to 1 slides the highlight.
  void _sheen(RRect r, double light, {Color? foil, double tint = 0}) {
    Color metal(Color base, double shade) => foil == null
        ? base
        : Color.lerp(
            base,
            Color.lerp(foil, const Color(0xFF000000), shade),
            tint,
          )!;
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1 + light * 0.9, 0),
          end: Alignment(1 + light * 0.9, 0.2),
          colors: <Color>[
            metal(const Color(0xFF38373C), 0.42),
            metal(_sheenHue(light), 0),
            metal(const Color(0xFF414045), 0.3),
          ],
          stops: const <double>[0, 0.5, 1],
          tileMode: TileMode.mirror,
        ).createShader(r.outerRect),
    );
  }

  // ── Marks ────────────────────────────────────────────────────────────────

  /// Icons and words are rasterised once and drawn as images. As live text
  /// inside a moving pose, every frame asks the engine for glyphs at a new
  /// scale, and rebuilding its atlas drops frames on device.
  static const double _stampScale = 4;
  static final Map<Object, (ui.Image, Size)> _stamps =
      <Object, (ui.Image, Size)>{};

  static (ui.Image, Size) _stamp(Object key, InlineSpan Function() text) =>
      _stamps.putIfAbsent(key, () {
        final TextPainter p = TextPainter(
          text: text(),
          textDirection: TextDirection.ltr,
        )..layout();
        final Size size = Size(p.width + 4, p.height + 8);
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        final Canvas c = Canvas(recorder)..scale(_stampScale);
        p.paint(c, const Offset(2, 4));
        final ui.Picture picture = recorder.endRecording();
        final ui.Image image = picture.toImageSync(
          (size.width * _stampScale).ceil(),
          (size.height * _stampScale).ceil(),
        );
        picture.dispose();
        p.dispose();
        return (image, size);
      });

  void _drawStamp((ui.Image, Size) stamp, Offset topLeft, Color color) {
    final (ui.Image image, Size size) = stamp;
    canvas.drawImageRect(
      image,
      Offset.zero & (size * _stampScale),
      topLeft & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  void glyph(IconData icon, Offset c, double size, Color color) {
    final (ui.Image, Size) stamp = _stamp(
      (icon.codePoint, size),
      () => TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          height: 1,
          color: const Color(0xFFFFFFFF),
        ),
      ),
    );
    _drawStamp(
      stamp,
      c - Offset(stamp.$2.width / 2, stamp.$2.height / 2),
      color,
    );
  }

  /// [align] is -1 for left edge at [p], 0 for centred, 1 for right edge.
  void label(
    String text,
    Offset p,
    double size,
    Color color, {
    FontWeight weight = FontWeight.w600,
    double align = -1,
  }) {
    final (ui.Image, Size) stamp = _stamp(
      (text, size, weight.value),
      () => TextSpan(
        text: text,
        style: AppFonts.ui(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: -0.02 * size,
          height: 1,
          color: const Color(0xFFFFFFFF),
        ),
      ),
    );
    final double width = stamp.$2.width - 4;
    _drawStamp(
      stamp,
      p - Offset(width * (align + 1) / 2 + 2, stamp.$2.height / 2),
      color,
    );
  }

  void bar(double x, double y, double w, double h, Color color) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(h / 2),
      ),
      Paint()..color = color,
    );
  }

  void dot(Offset c, double r, Color color) =>
      canvas.drawCircle(c, r, Paint()..color = color);

  /// Many equal dots in one call.
  void dots(List<Offset> at, double r, Color color) {
    if (at.isEmpty) return;
    canvas.drawPoints(
      ui.PointMode.points,
      at,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = r * 2
        ..color = color,
    );
  }

  void _arcs(Offset c, double size, Color color) {
    final Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size * 0.1
      ..color = color;
    for (int i = 0; i < 4; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: size * (0.22 + i * 0.22)),
        -0.62,
        1.24,
        false,
        p,
      );
    }
  }

  // ── Slabs ────────────────────────────────────────────────────────────────

  /// A panel with real thickness: the side is extruded behind the face so it
  /// shows whenever the pose turns.
  void slab(
    Matrix4 pose,
    Path shape,
    Rect rect, {
    double depth = 5,
    double light = 0,
    Color? fill,
    GraphiteBrand? brand,
    double tint = 0,
  }) {
    Color tinted(Color base, Color Function(GraphiteBrand) of) =>
        brand == null ? base : Color.lerp(base, of(brand), tint)!;
    final Color lo = tinted(Graphite.bodyLo, (GraphiteBrand b) => b.deep);
    final Color hi = tinted(Graphite.bodyHi, (GraphiteBrand b) => b.body);
    final Color side = tinted(
      Graphite.side,
      (GraphiteBrand b) => Color.lerp(b.deep, const Color(0xFF000000), 0.5)!,
    );
    const int steps = 3;
    for (int i = steps; i > 0; i--) {
      at(pose.clone()..translateByDouble(0, 0, -depth * i / steps, 1), () {
        canvas.drawPath(shape, Paint()..color = side);
        if (i < steps) return;
        canvas.drawPath(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = Graphite.edgeLo,
        );
      });
    }
    at(pose, () {
      canvas.drawPath(
        shape,
        Paint()
          ..shader = fill != null
              ? null
              : LinearGradient(
                  begin: Alignment(-1 + light, -0.5),
                  end: Alignment(1 + light, 0.5),
                  colors: <Color>[lo, hi, lo],
                  tileMode: TileMode.mirror,
                ).createShader(rect)
          ..color = fill ?? const Color(0xFF000000),
      );
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              tinted(
                Color.lerp(Graphite.edgeHi, _sheenHue(light), 0.5)!,
                (GraphiteBrand b) => b.foil,
              ),
              tinted(Graphite.edgeLo, (GraphiteBrand b) => b.body),
            ],
          ).createShader(rect),
      );
    });
  }

  static Path _rounded(Rect r, double radius) =>
      Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));

  static Path _ticketPath(Rect r, double notchX) {
    final Path holes = Path()
      ..addOval(Rect.fromCircle(center: Offset(notchX, r.top), radius: 9))
      ..addOval(Rect.fromCircle(center: Offset(notchX, r.bottom), radius: 9));
    return Path.combine(PathOperation.difference, _rounded(r, 16), holes);
  }

  static final Map<(GraphiteDoc, double, double), Path> _shapes =
      <(GraphiteDoc, double, double), Path>{};

  /// One wallet item. [lit] from 0 to 1 turns its glyph solid white, and
  /// [tint] floods a ticket with its [brand].
  void doc(
    GraphiteDoc kind,
    Matrix4 pose, {
    required double w,
    required double h,
    double light = 0,
    double lit = 0,
    GraphiteBrand? brand,
    double tint = 0,
  }) {
    final Rect r = Rect.fromCenter(center: Offset.zero, width: w, height: h);
    final bool ticket = kind.index >= GraphiteDoc.flight.index;
    final double notch = r.right - w * 0.27;
    slab(
      pose,
      _shapes.putIfAbsent((
        kind,
        w,
        h,
      ), () => ticket ? _ticketPath(r, notch) : _rounded(r, 16)),
      r,
      light: light,
      brand: brand,
      tint: tint,
    );
    final Color mark = Color.lerp(Graphite.mark, const Color(0xFFFFFFFF), lit)!;
    at(pose, () {
      switch (kind) {
        case GraphiteDoc.passport:
          _passport(r, light, mark);
        case GraphiteDoc.id:
          _idCard(r, light, mark);
        case GraphiteDoc.payment:
          _payment(r, light, mark);
        case GraphiteDoc.flight:
        case GraphiteDoc.train:
        case GraphiteDoc.film:
        case GraphiteDoc.bus:
          _ticket(kind, r, notch, light, mark, lit, brand, tint);
      }
    });
  }

  void _passport(Rect r, double light, Color mark) {
    // Spine, where the booklet folds.
    canvas.drawRect(
      Rect.fromLTWH(r.left + 13, r.top + 1, 1.2, r.height - 2),
      Paint()..color = const Color(0x66000000),
    );
    final double cy = r.top + math.min(r.height * 0.42, 92);
    glyph(CupertinoIcons.globe, Offset(6, cy), 76, mark);
    bar(-28, r.top + 20, 68, 5, Graphite.markQuiet);
    // The chip symbol every e-passport cover carries.
    final double by = cy + 70;
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..color = Graphite.mark;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(6, by), width: 34, height: 20),
        const Radius.circular(3),
      ),
      line,
    );
    canvas.drawCircle(Offset(6, by), 5, line);
  }

  void _idCard(Rect r, double light, Color mark) {
    _sheen(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(r.left + 1, r.top + 1, r.width - 2, 16),
        topLeft: const Radius.circular(15),
        topRight: const Radius.circular(15),
      ),
      light,
    );
    final Rect photo = Rect.fromLTWH(r.left + 18, r.top + 34, 54, 64);
    canvas.drawRRect(
      RRect.fromRectAndRadius(photo, const Radius.circular(9)),
      Paint()..color = const Color(0xFF333238),
    );
    glyph(CupertinoIcons.person_fill, photo.center, 36, mark);
    final double x = photo.right + 18;
    bar(x, r.top + 38, r.width * 0.36, 8, Graphite.mark);
    bar(x, r.top + 58, r.width * 0.26, 6, Graphite.markQuiet);
    bar(x, r.top + 74, r.width * 0.31, 6, Graphite.markQuiet);
    _groups(Offset(r.left + 20, r.bottom - 20), 3, Graphite.mark);
  }

  void _payment(Rect r, double light, Color mark) {
    _sheen(
      RRect.fromRectXY(
        Rect.fromLTWH(r.left + 0.6, r.top + 18, r.width - 1.2, r.height * 0.22),
        0,
        0,
      ),
      light,
    );
    _arcs(Offset(r.right - 40, r.bottom - 28), 26, mark);
    _groups(Offset(r.left + 20, r.bottom - 26), 4, Graphite.mark);
  }

  /// Number groups as dots, so no document ever shows an invented number.
  void _groups(Offset o, int groups, Color color) {
    dots(
      <Offset>[
        for (int g = 0; g < groups; g++)
          for (int d = 0; d < 4; d++) o + Offset(g * 36.0 + d * 7, 0),
      ],
      2,
      color,
    );
  }

  void _ticket(
    GraphiteDoc kind,
    Rect r,
    double notch,
    double light,
    Color mark,
    double lit,
    GraphiteBrand? brand,
    double tint,
  ) {
    const Color white = Color(0xFFFFFFFF);
    final double on = brand == null ? 0 : tint;
    // Grey marks go muddy on colour, so they become a wash of white.
    final Color strong = Color.lerp(
      Graphite.mark,
      const Color(0x8CFFFFFF),
      on,
    )!;
    final Color quiet = Color.lerp(
      Graphite.markQuiet,
      const Color(0x47FFFFFF),
      on,
    )!;
    mark = Color.lerp(mark, white, on)!;
    dots(
      <Offset>[
        for (double y = r.top + 18; y < r.bottom - 12; y += 8) Offset(notch, y),
      ],
      1.1,
      strong,
    );
    final ui.Image? logo = brand?.image;
    // One leaves before the other arrives, so they never read as a smudge.
    final double plain = logo == null ? 1 : (1 - on * 2.4).clamp(0.0, 1.0);
    final double named = ((on - 0.42) / 0.58).clamp(0.0, 1.0);
    if (plain > 0) {
      glyph(
        kind.glyph,
        Offset(r.left + 38, r.top + 38),
        34,
        mark.withValues(alpha: mark.a * plain),
      );
    }
    if (logo != null && named > 0) {
      canvas.drawImageRect(
        logo,
        Offset.zero & Size(logo.width.toDouble(), logo.height.toDouble()),
        // High enough to read on a card that is mostly covered.
        Offset(r.left + 22, r.top + 18) & brand!.mark,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = ColorFilter.mode(
            white.withValues(alpha: named),
            BlendMode.srcIn,
          ),
      );
    }
    final double right = notch - 22;
    bar(right - 62, r.top + 26, 62, 7, strong);
    bar(right - 40, r.top + 42, 40, 6, quiet);
    final double y = r.bottom - 34;
    if (kind == GraphiteDoc.film) {
      // Seats, yours picked out.
      Offset seat(int row, int i) =>
          Offset(r.left + 28 + i * 14.0, y - 16 + row * 14);
      dots(
        <Offset>[
          for (int row = 0; row < 3; row++)
            for (int i = 0; i < 9; i++)
              if (row != 1 || (i != 4 && i != 5)) seat(row, i),
        ],
        3.6,
        quiet,
      );
      dots(<Offset>[seat(1, 4), seat(1, 5)], 3.6, mark);
    } else {
      route(
        Offset(r.left + 28, y),
        Offset(right, y),
        kind == GraphiteDoc.flight ? 22 : 0,
        lit * 0.5,
        mark,
        quiet: quiet,
      );
    }
    // Stub.
    _sheen(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(notch + 18, r.top + 22, r.right - 18, r.bottom - 22),
        const Radius.circular(6),
      ),
      light,
      foil: brand?.foil,
      tint: on,
    );
  }

  /// A journey as dots, filled up to [progress].
  Offset route(
    Offset a,
    Offset b,
    double arc,
    double progress,
    Color on, {
    double r = 1.7,
    int n = 17,
    Color quiet = Graphite.markQuiet,
  }) {
    Offset point(double f) =>
        Offset.lerp(a, b, f)! + Offset(0, -arc * math.sin(f * math.pi));
    final List<Offset> done = <Offset>[];
    final List<Offset> ahead = <Offset>[];
    for (int i = 1; i < n; i++) {
      (i / n <= progress + 0.001 ? done : ahead).add(point(i / n));
    }
    dots(ahead, r, quiet);
    dots(done, r, on);
    dot(a, r * 2.6, on);
    dot(b, r * 2.6, progress > 0.999 ? on : quiet);
    return point(progress);
  }

  // ── Phone ────────────────────────────────────────────────────────────────

  static const Size phone = Size(236, 486);

  void phoneBody(Matrix4 pose, double light) {
    final Rect r = Rect.fromCenter(
      center: Offset.zero,
      width: phone.width,
      height: phone.height,
    );
    final Path shape = _shapes.putIfAbsent((
      GraphiteDoc.passport,
      phone.width,
      phone.height,
    ), () => _rounded(r, 46));
    at(pose, () {
      bar(r.right - 1, r.top + 118, 4, 56, const Color(0xFF3A393E));
    });
    slab(
      pose,
      shape,
      r,
      depth: 13,
      light: light,
      fill: const Color(0xFF050506),
    );
    at(pose, () {
      final Rect screen = r.deflate(8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(screen, const Radius.circular(38)),
        Paint()
          ..shader = RadialGradient(
            center: Alignment(light * 0.6, -0.35),
            radius: 0.9,
            colors: const <Color>[Color(0xFF29282D), Color(0xFF1A191C)],
          ).createShader(screen),
      );
      dot(Offset(0, r.top + 25), 6.5, const Color(0xFF000000));
    });
  }

  // ── White shapes ─────────────────────────────────────────────────────────

  /// [close] 0 is open with the shackle swung out, 1 is locked.
  void padlock(Offset c, double s, double swing, double drop) {
    const Color white = Color(0xFFFFFFFF);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(s);
    final double lift = (1 - drop) * -9;
    const double hinge = 15;
    // Turning about the right post reads as a 3D swing while the stroke keeps
    // its weight.
    final double left = hinge - 30 * math.cos((1 - swing) * math.pi);
    final double top = -34 + lift;
    final Path shackle = Path()
      ..moveTo(hinge, 4)
      ..lineTo(hinge, top + 15)
      ..cubicTo(hinge, top - 5, left, top - 5, left, top + 15)
      ..lineTo(left, drop > 0.5 || swing > 0.98 ? 4 + lift : top + 24);
    canvas.drawPath(
      shackle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.5
        ..strokeCap = StrokeCap.round
        ..color = white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-25, -3, 25, 39),
        const Radius.circular(8),
      ),
      Paint()..color = white,
    );
    canvas.restore();
  }

  static final Path _door = Path.combine(
    PathOperation.difference,
    DocketMarkGeometry.doorPath(),
    Path()
      ..addOval(Rect.fromCircle(center: DocketMarkGeometry.lock, radius: 66)),
  ).shift(-DocketMarkGeometry.door.center);

  /// The Docket door as a solid white tile with its lock cut through.
  void docketMark(Matrix4 pose, double width) {
    final double s = width / DocketMarkGeometry.door.width;
    const int steps = 6;
    for (int i = steps; i >= 0; i--) {
      at(
        pose.clone()
          ..translateByDouble(0, 0, -width * 0.1 * i / steps, 1)
          ..scaleByDouble(s, s, 1, 1),
        () => canvas.drawPath(
          _door,
          Paint()
            ..color = i == 0
                ? const Color(0xFFFFFFFF)
                : Color.lerp(
                    const Color(0xFF9A99A1),
                    const Color(0xFF57565C),
                    i / steps,
                  )!,
        ),
      );
    }
  }

  void check(Offset c, double s, double progress) {
    if (progress <= 0) return;
    final Path path = Path()
      ..moveTo(c.dx - 30 * s, c.dy + 2 * s)
      ..lineTo(c.dx - 9 * s, c.dy + 23 * s)
      ..lineTo(c.dx + 31 * s, c.dy - 22 * s);
    final ui.PathMetric m = path.computeMetrics().first;
    canvas.drawPath(
      m.extractPath(0, m.length * progress),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFFFFFFFF),
    );
  }
}
