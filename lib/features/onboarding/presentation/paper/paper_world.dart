import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'paper_assets.dart';
import 'paper_motion.dart';

/// Everything the paper sky needs to draw one frame.
class PaperFrame {
  const PaperFrame({
    required this.page,
    required this.time,
    required this.intro,
    required this.arrivals,
    required this.reduceMotion,
  });

  /// Continuous camera position, 0 (welcome) to 4 (sign in).
  final double page;

  /// Ambient clock in seconds; drives drift, bobbing and flutter.
  final double time;

  /// Seconds since the intro began. Large once it has played.
  final double intro;

  /// Ambient time at which the camera last came to rest on each scene.
  final List<double?> arrivals;

  final bool reduceMotion;

  double since(int scene) {
    final double? at = arrivals[scene];
    if (at == null) return -1;
    return reduceMotion ? 10 : time - at;
  }
}

/// Where the cream paper sheet that carries the copy begins.
double paperGroundTop(Size size) =>
    math.min(size.height * 0.56, size.height - 340);

/// The handmade paper diorama: a watercolour sky, torn cloud bands at five
/// depths, and the cut-outs for each scene. Layers further back move less as
/// the camera pans, and scene objects rise out of the clouds as the camera
/// arrives and sink back as it leaves, like the pages of a pop-up book.
class PaperWorld extends StatelessWidget {
  const PaperWorld({super.key, required this.frame, required this.safeTop});

  final PaperFrame frame;
  final double safeTop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final _Stage stage = _Stage(constraints.biggest, safeTop, frame);
        final double drift = frame.reduceMotion ? 0 : frame.time;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: <Widget>[
            _sky(stage),
            _sun(stage),
            stage.cloudRow(
              PaperAssets.cloudFar,
              top: stage.ground - stage.w * 0.52,
              tileWidth: stage.w * 1.35,
              shift: -frame.page * stage.w * 0.12 - drift * 3 * stage.s,
              introAt: 0.72,
              tint: const Color(0xFF8FB0D8),
            ),
            ..._plane(stage),
            stage.cloudRow(
              PaperAssets.cloudBack,
              top: stage.ground - stage.w * 0.42,
              tileWidth: stage.w * 1.15,
              shift: -frame.page * stage.w * 0.24 + drift * 5 * stage.s,
              introAt: 0.78,
              tint: const Color(0xFFB4CCE8),
            ),
            ..._train(stage),
            stage.cloudRow(
              PaperAssets.cloudMid,
              top: stage.ground - stage.w * 0.32,
              tileWidth: stage.w * 1.25,
              shift: -frame.page * stage.w * 0.40 - drift * 2.5 * stage.s,
              introAt: 0.84,
              tint: const Color(0xFFDCE7F3),
            ),
            ..._doors(stage),
            ..._securityScene(stage),
            ..._tickets(stage),
            ..._chipScene(stage),
            stage.cloudRow(
              PaperAssets.cloudFront,
              top: stage.ground - stage.w * 0.20,
              tileWidth: stage.w * 1.3,
              shift: -frame.page * stage.w * 0.72 - drift * 1.5 * stage.s,
              introAt: 0.90,
            ),
            _ground(stage),
            _dawn(stage),
          ],
        );
      },
    );
  }

  Widget _sky(_Stage stage) {
    const PaperPiece sky = PaperAssets.sky;
    final double width = math.max(stage.w * 1.15, stage.h * 1.04 / sky.aspect);
    return Positioned(
      left: (stage.w - width) / 2 - frame.page * stage.w * 0.025,
      top: -stage.h * 0.02 - frame.page * 2,
      width: width,
      height: width * sky.aspect,
      child: Image.asset(
        sky.path,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      ),
    );
  }

  /// One sun crosses the whole story: small and high while the tour runs,
  /// then it rises behind the door for sign in.
  Widget _sun(_Stage stage) {
    final double dawn = Curves.easeInOutCubic.transform(
      (frame.page - 3).clamp(0.0, 1.0),
    );
    final double x = lerpDouble(
      stage.w * 0.80 - frame.page * stage.w * 0.02,
      stage.w * 0.5,
      dawn,
    )!;
    final double y = lerpDouble(
      stage.top + stage.stageHeight * 0.14,
      stage.top + stage.stageHeight * 0.40,
      dawn,
    )!;
    final double grow = 0.45 + 0.55 * PaperMotion.spring(frame.intro - 0.95);
    final double width = lerpDouble(stage.w * 0.30, stage.w * 0.80, dawn)! * grow;
    return stage.piece(
      PaperAssets.sun,
      center: Offset(x, y),
      width: width,
      rotation: frame.reduceMotion ? 0 : frame.time * 0.025,
      opacity: PaperMotion.window(frame.intro, 0.85, 0.3),
    );
  }

  /// The door from the app icon opens the story and closes it.
  List<Widget> _doors(_Stage stage) {
    final List<Widget> out = <Widget>[];
    for (final int scene in const <int>[0, 4]) {
      final double local = frame.page - scene;
      if (local.abs() > 1.3) continue;
      final double width = stage.w * 0.40;
      final double height = width * PaperAssets.door.aspect;
      final double sink = math.pow(local.abs(), 1.6) * height * 0.55;
      final Offset center = Offset(
        stage.w * 0.5 - local * stage.w * 0.88,
        stage.ground - stage.w * 0.05 - height / 2 + sink,
      );
      final double breathe = frame.reduceMotion
          ? 1
          : 0.86 + 0.14 * math.sin(frame.time * 1.3);
      out.add(
        stage.glow(
          center: center.translate(0, -height * 0.04),
          diameter: stage.w * (scene == 4 ? 1.15 : 0.95),
          strength: 0.55 * PaperMotion.presence(local) * breathe *
              PaperMotion.window(frame.intro, 1.2, 0.5),
        ),
      );
      final Widget door = stage.piece(PaperAssets.door, center: center, width: width);
      out.add(
        scene == 0
            ? Positioned.fill(
                child: stage.hinge(
                  Stack(clipBehavior: Clip.none, children: <Widget>[door]),
                  at: 1.15,
                  pivot: Alignment(0, (center.dy + height * 0.42) / stage.h * 2 - 1),
                ),
              )
            : door,
      );
    }
    return out;
  }

  /// Scene 1: the passport floats in the sky and the amber lock drops onto
  /// the scene once the camera settles, swinging until it comes to rest.
  List<Widget> _securityScene(_Stage stage) {
    final double local = frame.page - 1;
    if (local.abs() > 1.4) return const <Widget>[];
    final double t = frame.reduceMotion ? 0 : frame.time;
    final double presence = PaperMotion.presence(local);

    final Widget passport = stage.piece(
      PaperAssets.passport,
      center: Offset(
        stage.w * 0.40 - local * stage.w * 0.78,
        stage.top + stage.stageHeight * 0.46 + math.sin(t * 1.1) * 6 * stage.s +
            local.abs() * stage.h * 0.05,
      ),
      width: stage.w * 0.50,
      rotation: -0.13 + math.sin(t * 0.8) * 0.035 - local * 0.4,
      opacity: (presence * 1.6).clamp(0.0, 1.0),
    );

    final double since = frame.since(1);
    final double drop = since < 0
        ? 0
        : PaperMotion.spring(since - 0.12, damping: 0.48, period: 0.5);
    final double lockWidth = stage.w * 0.24;
    final Widget lock = stage.piece(
      PaperAssets.lock,
      center: Offset(
        stage.w * 0.62 - local * stage.w * 0.95,
        stage.top + stage.stageHeight * 0.66 - (1 - drop) * stage.h * 0.8,
      ),
      width: lockWidth,
      rotation: PaperMotion.swing(since - 0.32, amplitude: 0.16) - local * 0.3,
      alignment: Alignment.topCenter,
    );
    return <Widget>[passport, lock];
  }

  /// Scene 2: an airliner crosses the high sky.
  List<Widget> _plane(_Stage stage) {
    final double local = frame.page - 2;
    if (local.abs() > 1.4) return const <Widget>[];
    final double t = frame.reduceMotion ? 0 : frame.time;
    return <Widget>[
      stage.piece(
        PaperAssets.plane,
        center: Offset(
          stage.w * 0.50 + math.sin(t * 0.32) * stage.w * 0.05 -
              local * stage.w * 0.75,
          stage.top + stage.stageHeight * 0.30 + math.sin(t * 0.9) * 4 * stage.s,
        ),
        width: stage.w * 0.60,
        rotation: -0.04 + math.sin(t * 0.7) * 0.025 + local * 0.12,
        opacity: (PaperMotion.presence(local) * 1.5).clamp(0.0, 1.0),
      ),
    ];
  }

  /// Scene 2: the train runs along the cloud tops, wheels hidden in cloud.
  List<Widget> _train(_Stage stage) {
    final double local = frame.page - 2;
    if (local.abs() > 1.4) return const <Widget>[];
    final double t = frame.reduceMotion ? 0 : frame.time;
    final double width = stage.w * 0.98;
    final double height = width * PaperAssets.train.aspect;
    final double chug = (math.sin(t * 7)).abs() * 1.2 * stage.s;
    return <Widget>[
      stage.piece(
        PaperAssets.train,
        center: Offset(
          stage.w * 0.50 - local * stage.w * 1.08 + math.sin(t * 0.4) * stage.w * 0.03,
          stage.ground - stage.w * 0.235 - height / 2 - chug +
              math.pow(local.abs(), 1.5) * height * 0.9,
        ),
        width: width,
      ),
    ];
  }

  /// Scene 2: tickets flutter in the wind, turning in depth like real paper.
  List<Widget> _tickets(_Stage stage) {
    final double local = frame.page - 2;
    if (local.abs() > 1.4) return const <Widget>[];
    final double t = frame.reduceMotion ? 0 : frame.time;
    final double presence = PaperMotion.presence(local);
    final List<(PaperPiece, Offset, double, double, double)> tickets =
        <(PaperPiece, Offset, double, double, double)>[
      // piece, position, depth, base angle, phase
      (PaperAssets.ticketRed, const Offset(0.22, 0.10), 0.80, -0.25, 0.0),
      (PaperAssets.ticketBlue, const Offset(0.16, 0.52), 1.10, 0.18, 1.7),
      (PaperAssets.ticketAmber, const Offset(0.84, 0.56), 0.95, -0.12, 3.1),
    ];
    return <Widget>[
      for (final (PaperPiece piece, Offset at, double depth, double angle, double phase)
          in tickets)
        stage.piece(
          piece,
          center: Offset(
            stage.w * at.dx - local * stage.w * depth,
            stage.top + stage.stageHeight * at.dy + math.sin(t * 1.3 + phase) * 7 * stage.s,
          ),
          width: stage.w * 0.25,
          rotation: angle + math.sin(t * 1.1 + phase) * 0.12 - local * 0.5,
          tiltY: math.sin(t * 0.8 + phase) * 0.55,
          opacity: (presence * 1.8).clamp(0.0, 1.0),
        ),
    ];
  }

  /// Scene 3: a hand reaches in from the edge and taps a phone to the
  /// passport; amber rings rise from the chip after every tap.
  List<Widget> _chipScene(_Stage stage) {
    final double local = frame.page - 3;
    if (local.abs() > 1.3) return const <Widget>[];
    final double width = stage.w * 1.0;
    final double height = width * PaperAssets.phone.aspect;
    final double since = frame.since(3);
    const double cycle = 2.6;
    final double phase = since < 0 ? -1 : (since % cycle) / cycle;
    final double dip = phase >= 0 && phase < 0.16
        ? math.sin(phase / 0.16 * math.pi) * 9 * stage.s
        : 0;
    final double left = -stage.w * 0.08 - local.abs() * stage.w * 0.95;
    final double top = stage.top + stage.stageHeight * 0.58 - height / 2 + dip;
    final Offset chip = Offset(left + width * 0.63, top + height * 0.64);

    final List<Widget> out = <Widget>[];
    if (since >= 0 && !frame.reduceMotion) {
      final double cycleTime = since % cycle;
      for (int i = 0; i < 3; i++) {
        final double r = (cycleTime - 0.25 - i * 0.28) / 1.5;
        if (r <= 0 || r >= 1) continue;
        out.add(stage.ring(center: chip, progress: r, scale: stage.w));
      }
    }
    out.insert(
      0,
      stage.piece(
        PaperAssets.phone,
        center: Offset(left + width / 2, top + height / 2),
        width: width,
        rotation: local * 0.15,
      ),
    );
    return out;
  }

  Widget _ground(_Stage stage) {
    const PaperPiece ground = PaperAssets.ground;
    final double width = stage.w * 1.22;
    final double scale = width / ground.width;
    final double rise = (1 - PaperMotion.spring(frame.intro - 0.45, damping: 0.8)) *
        stage.h * 0.6;
    return Positioned(
      left: -stage.w * 0.11 - frame.page * stage.w * 0.012,
      top: stage.ground - stage.w * 0.035 - ground.pad * scale + rise,
      width: width,
      height: width * ground.aspect,
      child: Image.asset(
        ground.path,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      ),
    );
  }

  /// Warm morning light over the sign-in scene.
  Widget _dawn(_Stage stage) {
    final double dawn = (frame.page - 3).clamp(0.0, 1.0);
    if (dawn <= 0) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                const Color(0xFFFFB43C).withValues(alpha: 0.20 * dawn),
                const Color(0xFFFFB43C).withValues(alpha: 0.0),
              ],
              stops: const <double>[0, 0.62],
            ),
          ),
        ),
      ),
    );
  }
}

/// Layout constants for one frame, plus builders for the repeated pieces.
class _Stage {
  _Stage(Size size, double safeTop, this.frame)
      : w = size.width,
        h = size.height,
        s = size.width / 390,
        top = safeTop + 8,
        ground = paperGroundTop(size);

  final PaperFrame frame;
  final double w;
  final double h;
  final double s;
  final double top;
  final double ground;

  double get stageHeight => ground - top;

  /// Folds a layer up from lying flat to standing, hinged on its base, the
  /// way a pop-up book page stands when the book opens.
  Widget hinge(Widget child, {required double at, Alignment pivot = Alignment.bottomCenter}) {
    final double t = frame.intro - at;
    if (t >= 1.6) return child;
    if (t <= 0) return const SizedBox.shrink();
    final double up = PaperMotion.spring(t, damping: 0.58, period: 0.62);
    final double fade = PaperMotion.window(t, 0, 0.12);
    return Opacity(
      opacity: fade,
      child: Transform(
        alignment: pivot,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0016)
          ..rotateX((1 - up) * 1.35),
        child: child,
      ),
    );
  }

  Widget piece(
    PaperPiece piece, {
    required Offset center,
    required double width,
    double rotation = 0,
    double tiltY = 0,
    double opacity = 1,
    Alignment alignment = Alignment.center,
  }) {
    if (opacity <= 0.001) return const SizedBox.shrink();
    final double height = width * piece.aspect;
    Widget image = Image.asset(
      piece.path,
      width: width,
      height: height,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      color: opacity < 1 ? Color.fromRGBO(255, 255, 255, opacity) : null,
      colorBlendMode: opacity < 1 ? BlendMode.modulate : null,
    );
    if (rotation != 0 || tiltY != 0) {
      image = Transform(
        alignment: alignment,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0012)
          ..rotateZ(rotation)
          ..rotateY(tiltY),
        child: image,
      );
    }
    return Positioned(
      left: center.dx - width / 2,
      top: center.dy - height / 2,
      width: width,
      height: height,
      child: image,
    );
  }

  /// A torn cloud band repeated across the screen and wrapped as it scrolls.
  Widget cloudRow(
    PaperPiece piece, {
    required double top,
    required double tileWidth,
    required double shift,
    required double introAt,
    Color? tint,
  }) {
    final double height = tileWidth * piece.aspect;
    final double step = tileWidth * (1 - 2 * piece.pad / piece.width) - 6 * s;
    double start = shift % step;
    if (start > 0) start -= step;
    final List<Widget> tiles = <Widget>[];
    for (double x = start - step * 0.1; x < w + step * 0.1; x += step) {
      tiles.add(
        Positioned(
          left: x - tileWidth * piece.pad / piece.width,
          top: 0,
          width: tileWidth,
          height: height,
          child: Image.asset(
            piece.path,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            color: tint,
            colorBlendMode: tint == null ? null : BlendMode.modulate,
          ),
        ),
      );
    }
    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: height,
      child: hinge(
        Stack(clipBehavior: Clip.none, children: tiles),
        at: introAt,
        // Hinge on the torn band, not on the solid paper below it.
        pivot: const Alignment(0, 0.2),
      ),
    );
  }

  /// Warm light from inside a doorway.
  Widget glow({
    required Offset center,
    required double diameter,
    required double strength,
  }) {
    if (strength <= 0.001) return const SizedBox.shrink();
    return Positioned(
      left: center.dx - diameter / 2,
      top: center.dy - diameter / 2,
      width: diameter,
      height: diameter,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[
                const Color(0xFFFFD27A).withValues(alpha: strength),
                const Color(0xFFFFB43C).withValues(alpha: strength * 0.35),
                const Color(0xFFFFB43C).withValues(alpha: 0),
              ],
              stops: const <double>[0, 0.35, 1],
            ),
          ),
        ),
      ),
    );
  }

  /// One expanding ring of warm light from the passport chip.
  Widget ring({
    required Offset center,
    required double progress,
    required double scale,
  }) {
    final double eased = Curves.easeOutCubic.transform(progress);
    final double diameter = scale * (0.08 + eased * 0.62);
    final double alpha = (1 - progress) * 0.85;
    return Positioned(
      left: center.dx - diameter / 2,
      top: center.dy - diameter / 2,
      width: diameter,
      height: diameter,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFFFFC560).withValues(alpha: alpha),
              width: 2.4 * s,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFFFFB43C).withValues(alpha: alpha * 0.5),
                blurRadius: 14 * s,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
