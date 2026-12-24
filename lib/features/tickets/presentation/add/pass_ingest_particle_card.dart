import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../core/haptics/haptic_service.dart';
import '../../../../core/sound/sound_service.dart';
import '../../application/pass_ingest_controller.dart';
import '../../application/pass_ingest_service.dart';
import '../../domain/pass_catalog.dart';
import '../../domain/pass_ingest.dart';
import '../../domain/pass_status.dart';

class PassIngestParticleCard extends StatefulWidget {
  const PassIngestParticleCard({
    super.key,
    required this.state,
    required this.isActive,
    required this.onFinished,
  });

  final PassIngestUiState state;
  final bool isActive;
  final VoidCallback onFinished;

  @override
  State<PassIngestParticleCard> createState() => _PassIngestParticleCardState();
}

class _PassIngestParticleCardState extends State<PassIngestParticleCard>
    with TickerProviderStateMixin {
  late final AnimationController _entrance;
  late final AnimationController _flow;
  late final AnimationController _outcome;
  late final AnimationController _done;
  late final AnimationController _stage;
  bool _reduceMotion = false;
  String? _handledSuccessId;
  PassIngestException? _handledError;
  Timer? _clearTimer;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..forward();
    _flow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6400),
    );
    _outcome = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _done = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 880),
    );
    _stage = AnimationController(
      vsync: this,
      value: _loadingStageFor(widget.state),
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion != reduce) _reduceMotion = reduce;
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant PassIngestParticleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.runtimeType != widget.state.runtimeType) {
      _clearTimer?.cancel();
      _outcome.value = 0;
      _done.value = 0;
    }
    _syncMotion();
  }

  void _syncMotion() {
    final PassIngestUiState state = widget.state;
    if (state is PassIngestRunning) {
      _handledError = null;
      final double target = _loadingStageFor(state);
      if (_reduceMotion || !widget.isActive) {
        _stage.value = target;
      } else if (_stage.value != target) {
        _stage.animateTo(target, curve: Curves.easeInOutCubic);
      }
    } else {
      // Freeze the live field before resolving it; switching to stage 1 here
      // would move every particle on the first completion frame.
      _stage.stop();
    }
    final bool shouldFlow =
        widget.isActive && !_reduceMotion && state is PassIngestRunning;
    if (shouldFlow && !_flow.isAnimating) {
      _flow.repeat();
    } else if (!shouldFlow && _flow.isAnimating) {
      _flow.stop(canceled: false);
    }

    if (!widget.isActive) return;
    if (state is PassIngestSucceeded) {
      if (_handledSuccessId == state.item.id) return;
      _handledSuccessId = state.item.id;
      HapticService.success();
      SoundService.success();
      _done.duration = _reduceMotion
          ? const Duration(milliseconds: 1)
          : const Duration(milliseconds: 880);
      _done.forward(from: 0);
      _outcome.duration = _reduceMotion
          ? const Duration(milliseconds: 200)
          : const Duration(milliseconds: 520);
      _outcome.forward(from: 0).then((_) {
        if (!mounted) return;
        // The sentence stays long enough to read, then the overlay leaves and
        // the wallet is showing the pass. Archive needs a slightly longer hold
        // because the pass will not be on this tab.
        final bool archived = state.item.status == TicketStatus.expired;
        _scheduleClear(
          archived
              ? Duration(milliseconds: _reduceMotion ? 1200 : 1800)
              : Duration(milliseconds: _reduceMotion ? 900 : 1400),
        );
      });
    } else if (state is PassIngestFailed) {
      if (identical(_handledError, state.error)) return;
      _handledError = state.error;
      HapticService.error();
      _outcome.duration = _reduceMotion
          ? const Duration(milliseconds: 200)
          : const Duration(milliseconds: 360);
      _outcome.forward(from: 0).then((_) {
        if (mounted) _scheduleClear(const Duration(milliseconds: 2400));
      });
    }
  }

  void _scheduleClear(Duration delay) {
    _clearTimer?.cancel();
    _clearTimer = Timer(delay, () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _clearTimer?.cancel();
    _entrance.dispose();
    _flow.dispose();
    _outcome.dispose();
    _done.dispose();
    _stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PassIngestUiState state = widget.state;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color ink = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF171719);
    final Color muted = ink.withValues(alpha: 0.58);
    final Color veil = isDark
        ? const Color(0xFF101012)
        : const Color(0xFFF8F8FA);

    final String semanticsLabel = _semanticsLabel(state);
    final Animation<double> fade = CurvedAnimation(
      parent: _entrance,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: fade,
      child: Semantics(
        liveRegion: true,
        label: semanticsLabel,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                // Quiet the ticket directly behind the field. Feather the
                // veil into the surrounding wallet, with no panel edge.
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.04),
                      radius: 0.85,
                      colors: <Color>[
                        veil.withValues(alpha: isDark ? 0.68 : 0.84),
                        veil.withValues(alpha: isDark ? 0.5 : 0.7),
                        veil.withValues(alpha: 0),
                      ],
                      stops: const <double>[0, 0.48, 1],
                    ),
                  ),
                ),
              ),
            ),
            RepaintBoundary(
              child: ExcludeSemantics(
                child: CustomPaint(
                  painter: _PassParticlePainter(
                    flow: _flow,
                    outcome: _outcome,
                    mode: _modeFor(state),
                    loadingStage: _stage,
                    isDark: isDark,
                    reduceMotion: _reduceMotion,
                  ),
                ),
              ),
            ),
            _Content(
              state: state,
              outcome: _outcome,
              done: _done,
              ink: ink,
              muted: muted,
            ),
          ],
        ),
      ),
    );
  }
}

enum _ParticleMode { loading, success, archive, failure }

_ParticleMode _modeFor(PassIngestUiState state) {
  if (state is PassIngestFailed) return _ParticleMode.failure;
  if (state is PassIngestSucceeded) {
    return state.item.status == TicketStatus.expired
        ? _ParticleMode.archive
        : _ParticleMode.success;
  }
  return _ParticleMode.loading;
}

double _loadingStageFor(PassIngestUiState state) {
  if (state is! PassIngestRunning) return 1;
  return switch (state.phase) {
    PassIngestPhase.readingSource => 0,
    PassIngestPhase.submitting => 0.5,
    PassIngestPhase.syncingWallet => 1,
  };
}

String _semanticsLabel(PassIngestUiState state) {
  return switch (state) {
    PassIngestRunning() =>
      '${_loadingTitle(state)}. ${_loadingDescription(state)}',
    PassIngestSucceeded(:final item) =>
      '${_addedTitle(item)}. ${_addedDescription(item)}',
    PassIngestFailed(:final error) =>
      '${_errorTitle(error.code)}. ${error.message}',
    _ => '',
  };
}

String _loadingTitle(PassIngestRunning state) {
  return switch (state.phase) {
    PassIngestPhase.readingSource => 'Reading your ticket',
    PassIngestPhase.submitting when state.request is PnrPassIngestRequest =>
      'Finding your booking',
    PassIngestPhase.submitting => 'Building your pass',
    PassIngestPhase.syncingWallet => 'Syncing your wallet',
  };
}

String _loadingDescription(PassIngestRunning state) {
  return switch (state.phase) {
    PassIngestPhase.readingSource =>
      'Checking the file and looking for its gate code.',
    PassIngestPhase.submitting when state.request is PnrPassIngestRequest =>
      'Checking the PNR and preparing your train pass.',
    PassIngestPhase.submitting =>
      'Extracting the details and preparing your pass.',
    PassIngestPhase.syncingWallet =>
      'Fetching the finished pass and refreshing your wallet.',
  };
}

String _subjectFor(WalletPassItem item) {
  final String label = switch (item) {
    TrainPassItem(:final ticket) => ticket.trainName,
    MoviePassItem(:final pass) => pass.movieTitle,
    BusPassItem(:final pass) => pass.operator,
    FlightPassItem(:final pass) => pass.airline,
  };
  return label.trim().isEmpty ? 'Your pass' : label.trim();
}

String _addedTitle(WalletPassItem item) {
  final String thing = switch (item.kind) {
    PassKind.train => 'train ticket',
    PassKind.movie => 'movie ticket',
    PassKind.bus => 'bus ticket',
    PassKind.flight => 'boarding pass',
  };
  return item.status == TicketStatus.expired
      ? 'Your $thing is in Archive'
      : 'Your $thing is added';
}

String _addedDescription(WalletPassItem item) {
  final String name = _subjectFor(item);
  if (item.status == TicketStatus.expired) {
    final String where = name == 'Your pass'
        ? 'Its date has passed, so it is in Archive.'
        : '$name was saved to Archive because its date has passed.';
    if (item.passCode == null) {
      return '$where No boarding code was found.';
    }
    return where;
  }
  if (item.passCode == null) {
    return 'No boarding code was found. Keep your original ticket available.';
  }
  return name == 'Your pass' ? "It's in your wallet." : name;
}

String _errorTitle(PassIngestCode code) {
  return switch (code) {
    PassIngestCode.needsRemote => 'Connect a server',
    PassIngestCode.needsAuth => 'Sign in required',
    PassIngestCode.invalidPnr => 'Check the PNR',
    PassIngestCode.fileTooLarge => 'File too large',
    PassIngestCode.unsupportedFile => 'Unsupported file',
    PassIngestCode.rateLimited => 'Scan limit reached',
    PassIngestCode.unreadable => 'Could not read pass',
    PassIngestCode.failed => 'Could not add pass',
  };
}

class _Content extends StatelessWidget {
  const _Content({
    required this.state,
    required this.outcome,
    required this.done,
    required this.ink,
    required this.muted,
  });

  final PassIngestUiState state;
  final Animation<double> outcome;
  final Animation<double> done;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    if (state is PassIngestRunning) return const SizedBox.shrink();

    if (state case PassIngestSucceeded(:final item)) {
      return _AddedMoment(
        title: _addedTitle(item),
        description: _addedDescription(item),
        done: done,
        ink: ink,
        muted: muted,
      );
    }

    if (state case PassIngestFailed(:final error)) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: outcome, curve: Curves.easeOutCubic),
        child: _QuietLine(
          title: _errorTitle(error.code),
          description: error.message,
          ink: ink,
          muted: muted,
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

/// The moment after the particles leave: a ring closes, a tick draws, and
/// the sentence arrives. Ink, not a status color, so it belongs to the field.
class _AddedMoment extends StatelessWidget {
  const _AddedMoment({
    required this.title,
    required this.description,
    required this.done,
    required this.ink,
    required this.muted,
  });

  final String title;
  final String description;
  final Animation<double> done;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: done,
      builder: (BuildContext context, Widget? _) {
        final double t = done.value;
        final double markScale = 0.94 + 0.06 * _interval(t, 0, 0.45);
        final double titleT = _interval(t, 0.38, 0.78);
        final double detailT = _interval(t, 0.56, 1);
        return Align(
          alignment: const Alignment(0, -0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 36),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Transform.scale(
                  scale: markScale,
                  child: CustomPaint(
                    size: const Size.square(84),
                    painter: _DoneMarkPainter(progress: t, color: ink),
                  ),
                ),
                const SizedBox(height: 28),
                Opacity(
                  opacity: titleT,
                  child: Transform.translate(
                    offset: Offset(0, (1 - titleT) * 10),
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: ink,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.45,
                        height: 1.15,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Opacity(
                  opacity: detailT,
                  child: Transform.translate(
                    offset: Offset(0, (1 - detailT) * 8),
                    child: Text(
                      description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: muted,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QuietLine extends StatelessWidget {
  const _QuietLine({
    required this.title,
    required this.description,
    required this.ink,
    required this.muted,
  });

  final String title;
  final String description;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ink,
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.35,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: muted,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _interval(double t, double start, double end) {
  if (t <= start) return 0;
  if (t >= end) return 1;
  final double u = (t - start) / (end - start);
  return Curves.easeOutCubic.transform(u);
}

class _DoneMarkPainter extends CustomPainter {
  _DoneMarkPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = size.width / 2 - 3;
    final double ring = _interval(progress, 0, 0.55);
    final double tick = _interval(progress, 0.42, 1);
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color.withValues(alpha: 0.06 * ring)
        ..style = PaintingStyle.fill,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      ring * math.pi * 2,
      false,
      stroke,
    );
    if (tick <= 0) return;

    final Path check = Path()
      ..moveTo(center.dx - radius * 0.34, center.dy + radius * 0.02)
      ..lineTo(center.dx - radius * 0.08, center.dy + radius * 0.28)
      ..lineTo(center.dx + radius * 0.38, center.dy - radius * 0.26);
    for (final ui.PathMetric metric in check.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * tick), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _DoneMarkPainter old) =>
      old.progress != progress || old.color != color;
}

class _PassParticlePainter extends CustomPainter {
  _PassParticlePainter({
    required this.flow,
    required this.outcome,
    required this.mode,
    required this.loadingStage,
    required this.isDark,
    required this.reduceMotion,
  }) : super(
         repaint: Listenable.merge(<Listenable>[flow, outcome, loadingStage]),
       );

  final Animation<double> flow;
  final Animation<double> outcome;
  final _ParticleMode mode;
  final Animation<double> loadingStage;
  final bool isDark;
  final bool reduceMotion;

  static final List<_ParticleSeed> _seeds = _makeSeeds();
  static const double _tau = math.pi * 2;
  static const double _invTau = 1.0 / _tau;

  // Precomputed time-invariant per-particle arrays so the 60-120fps paint loop
  // avoids 840 Color.lerp, 960 math.pow, and 25 MaskFilter.blur calls per frame.
  static final Float32List _preDepth = Float32List.fromList([
    for (final s in _seeds) (s.depth + 1) / 2,
  ]);
  static final Float32List _preEdge = Float32List.fromList([
    for (final s in _seeds) 1 - _smoothstep((s.radial - 0.8) / 0.2),
  ]);
  static final Float32List _preRadialBase = Float32List.fromList([
    for (final s in _seeds) 0.2 + s.radial * 0.8,
  ]);
  static final Float32List _prePowDelta = Float32List.fromList([
    for (final s in _seeds) (1.8 + s.speed * 0.4) - 2.0,
  ]);
  static final Uint8List _preFalls = Uint8List.fromList([
    for (final s in _seeds) s.speed > 0.68 ? 2 : 1,
  ]);
  static final Float32List _prePerspX = Float32List.fromList([
    for (var i = 0; i < _seeds.length; i++) 0.78 + _preDepth[i] * 0.26,
  ]);
  static final Float32List _prePerspY = Float32List.fromList([
    for (var i = 0; i < _seeds.length; i++) 0.7 + _preDepth[i] * 0.2,
  ]);
  static final Float32List _preBodyOpDark = Float32List.fromList([
    for (var i = 0; i < _seeds.length; i++)
      _seeds[i].alpha * (0.38 + _preDepth[i] * 0.62) * _preEdge[i],
  ]);
  static final Float32List _preBodyOpLight = Float32List.fromList([
    for (var i = 0; i < _seeds.length; i++)
      (0.72 + _seeds[i].alpha * 0.28) *
          (0.56 + _preDepth[i] * 0.44) *
          _preEdge[i],
  ]);
  static final Float32List _preGrainDark = Float32List.fromList([
    for (var i = 0; i < _seeds.length; i++)
      0.24 + _seeds[i].size * 0.48 + _preDepth[i] * _preDepth[i] * 0.48,
  ]);
  static final Float32List _preGrainLight = Float32List.fromList([
    for (var i = 0; i < _seeds.length; i++)
      0.38 + _seeds[i].size * 0.54 + _preDepth[i] * _preDepth[i] * 0.7,
  ]);
  static final List<Color> _preColorDark = List<Color>.generate(_seeds.length, (
    i,
  ) {
    return Color.lerp(
      const Color(0xFFF9FAFF),
      const Color(0xFFA9C8E8),
      _seeds[i].coolness * 0.5,
    )!;
  }, growable: false);
  static final List<Color> _preColorLight = List<Color>.generate(
    _seeds.length,
    (i) {
      return Color.lerp(
        const Color(0xFF202228),
        const Color(0xFF686C74),
        0.12 + (1 - _preDepth[i]) * 0.55,
      )!;
    },
    growable: false,
  );

  // Fast approximation of pow(cycle, 2 + delta) for cycle in [0, 1] and
  // delta in [-0.2, +0.2]: avoids 960 transcendental math.pow calls per frame.
  @pragma('vm:prefer-inline')
  static double _fastGravity(double cycle, double powDelta) {
    final double sq = cycle * cycle;
    return sq * (1.0 + powDelta * (cycle - 1.0));
  }

  final Paint _particlePaint = Paint()..style = PaintingStyle.fill;
  final Paint _trailPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _haloPaint = Paint()..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height * 0.48);
    final double radius = math.min(size.width * 0.44, size.height * 0.34);
    final Color particleCool = isDark
        ? const Color(0xFFA9C8E8)
        : const Color(0xFF686C74);
    final double time = reduceMotion ? 0 : flow.value * _tau;
    final double timeNorm = time * _invTau;
    final double prevTimeNorm = (time - 0.055) * _invTau;
    final double settle = outcome.value;
    final double motionSettle = _smoothstep(settle);
    final double stageVal = loadingStage.value;
    final double gravityScale = 0.9 + stageVal * 0.06;
    final double swirlScale = 2.6 + stageVal * 0.35;
    final double outcomeFade = mode == _ParticleMode.success
        ? (1 - _smoothstep((settle - 0.18) / 0.82))
        : (mode != _ParticleMode.loading ? (1 - _smoothstep(settle)) : 1.0);

    final Paint particle = _particlePaint;
    final Paint trail = _trailPaint;
    final Paint halo = _haloPaint;

    // Light surfaces use crisp graphite and tonal depth. Reserve luminous
    // atmosphere for dark surfaces, where it actually adds contrast.
    if (isDark) {
      final double atmosphere = 0.055 * (1 - settle);
      if (atmosphere > 0.001) {
        canvas.drawCircle(
          center,
          radius * 1.1,
          Paint()
            ..shader = ui.Gradient.radial(
              center,
              radius * 1.1,
              <Color>[
                particleCool.withValues(alpha: atmosphere),
                particleCool.withValues(alpha: atmosphere * 0.4),
                particleCool.withValues(alpha: 0),
              ],
              <double>[0, 0.48, 1],
            ),
        );
      }
    }

    if (outcomeFade <= 0.004) return;

    final List<Color> baseColors = isDark ? _preColorDark : _preColorLight;
    final Float32List bodyOps = isDark ? _preBodyOpDark : _preBodyOpLight;
    final Float32List grainRadii = isDark ? _preGrainDark : _preGrainLight;
    final double cx = center.dx;
    final double cy = center.dy;
    final int count = _seeds.length;

    for (int i = 0; i < count; i++) {
      final _ParticleSeed seed = _seeds[i];
      final int falls = _preFalls[i];
      final double cycle = (seed.phase + timeNorm * falls) % 1.0;
      final double life =
          _smoothstep(cycle / 0.14) * _smoothstep((1 - cycle) / 0.16);
      if (life <= 0.004) continue;

      final double shimmer = reduceMotion
          ? 0.82
          : 0.84 + 0.16 * math.sin(time + seed.phase * _tau);
      final double alpha = bodyOps[i] * shimmer * life * outcomeFade;
      if (alpha <= 0.004) continue;

      final double gravity = _fastGravity(cycle, _prePowDelta[i]);
      final double distNorm = _preRadialBase[i] * (1 - gravity * gravityScale);
      final double distance = radius * distNorm;
      final double angle =
          seed.angle +
          (1 - distNorm) * swirlScale +
          seed.drift * 0.14 * math.sin(cycle * math.pi);
      final double x = math.cos(angle) * distance * _prePerspX[i];
      final double y = math.sin(angle) * distance * _prePerspY[i];
      Offset position = Offset(
        cx + x + y * 0.16,
        cy + y - x * 0.12 + seed.depth * radius * 0.08 * (1 - gravity),
      );

      if (!reduceMotion && mode == _ParticleMode.archive) {
        position = Offset.lerp(
          position,
          _archiveTarget(seed, center, radius),
          motionSettle,
        )!;
      } else if (!reduceMotion && mode == _ParticleMode.failure) {
        position = Offset.lerp(
          position,
          _failureTarget(seed, center, radius),
          motionSettle,
        )!;
      } else if (!reduceMotion && mode == _ParticleMode.success) {
        position = _successPosition(
          position,
          seed,
          center: center,
          radius: radius,
          settle: motionSettle,
        );
      }

      final Color baseColor = baseColors[i];
      final Color color = mode == _ParticleMode.failure
          ? Color.lerp(baseColor, const Color(0xFFCE756C), motionSettle * 0.65)!
          : baseColor;
      if (!reduceMotion &&
          i % 7 == 0 &&
          mode == _ParticleMode.loading &&
          cycle > 0.15 &&
          cycle < 0.85) {
        final double pCycle = (seed.phase + prevTimeNorm * falls) % 1.0;
        final double pGrav = _fastGravity(pCycle, _prePowDelta[i]);
        final double pDistNorm = _preRadialBase[i] * (1 - pGrav * gravityScale);
        final double pDist = radius * pDistNorm;
        final double pAngle =
            seed.angle +
            (1 - pDistNorm) * swirlScale +
            seed.drift * 0.14 * math.sin(pCycle * math.pi);
        final double px = math.cos(pAngle) * pDist * _prePerspX[i];
        final double py = math.sin(pAngle) * pDist * _prePerspY[i];
        final Offset previous = Offset(
          cx + px + py * 0.16,
          cy + py - px * 0.12 + seed.depth * radius * 0.08 * (1 - pGrav),
        );
        final Offset tail = Offset.lerp(previous, position, 0.28)!;
        trail
          ..color = color.withValues(alpha: alpha * 0.18)
          ..strokeWidth = 0.35 + seed.size * 0.3;
        canvas.drawLine(tail, position, trail);
      }
      final double grainRadius = grainRadii[i];
      if (isDark && i % 17 == 0 && _preDepth[i] > 0.55) {
        // Soft unblurred halo replaces 25 per-frame MaskFilter.blur passes.
        halo.color = color.withValues(alpha: alpha * 0.16);
        canvas.drawCircle(position, grainRadius * 2.4, halo);
      }
      particle.color = color.withValues(alpha: alpha);
      canvas.drawCircle(position, grainRadius, particle);
    }
  }

  static Offset _successPosition(
    Offset roaming,
    _ParticleSeed seed, {
    required Offset center,
    required double radius,
    required double settle,
  }) {
    final Offset delta = roaming - center;
    final double angle =
        math.atan2(delta.dy, delta.dx) + settle * (0.38 + seed.speed * 0.24);
    final double distance = _lerp(
      delta.distance,
      radius * (0.035 + seed.radial * 0.045),
      settle,
    );
    return center + Offset.fromDirection(angle, distance);
  }

  static Offset _archiveTarget(
    _ParticleSeed seed,
    Offset center,
    double radius,
  ) {
    final double distance = radius * (0.23 + seed.radial * 0.075);
    return center + Offset.fromDirection(seed.angle, distance);
  }

  static Offset _failureTarget(
    _ParticleSeed seed,
    Offset center,
    double radius,
  ) {
    final double split = seed.phase > 0.5 ? 1 : -1;
    final double angle = seed.angle + split * 0.22;
    final double distance = radius * (0.3 + seed.radial * 0.24);
    return center +
        Offset.fromDirection(angle, distance) +
        Offset(split * radius * 0.075, split * seed.depth * radius * 0.025);
  }

  static List<_ParticleSeed> _makeSeeds() {
    final math.Random random = math.Random(0xD0C7E7);
    final List<_ParticleSeed> seeds = List<_ParticleSeed>.generate(
      840,
      (index) => _ParticleSeed(
        // Loose overlapping streams, with a fifth of the grains left free
        // around them so the silhouette never becomes a rigid spiral icon.
        angle: index % 5 == 0
            ? random.nextDouble() * _tau
            : (index % 3) * _tau / 3 + (random.nextDouble() - 0.5) * 0.48,
        radial: 0.035 + math.sqrt(random.nextDouble()) * 0.965,
        phase: random.nextDouble(),
        depth: random.nextDouble() * 2 - 1,
        drift: random.nextDouble() * 2 - 1,
        size: 0.28 + random.nextDouble() * 0.9,
        alpha: 0.34 + random.nextDouble() * 0.6,
        speed: 0.12 + random.nextDouble() * 0.88,
        coolness: random.nextDouble(),
      ),
      growable: false,
    );
    // Paint the faint distant grains first, sharp foreground grains last.
    seeds.sort((a, b) => a.depth.compareTo(b.depth));
    return seeds;
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static double _smoothstep(double value) {
    final double t = value.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  @override
  bool shouldRepaint(covariant _PassParticlePainter oldDelegate) =>
      oldDelegate.mode != mode ||
      oldDelegate.loadingStage != loadingStage ||
      oldDelegate.isDark != isDark ||
      oldDelegate.reduceMotion != reduceMotion;
}

class _ParticleSeed {
  const _ParticleSeed({
    required this.angle,
    required this.radial,
    required this.phase,
    required this.depth,
    required this.drift,
    required this.size,
    required this.alpha,
    required this.speed,
    required this.coolness,
  });

  final double angle;
  final double radial;
  final double phase;
  final double depth;
  final double drift;
  final double size;
  final double alpha;
  final double speed;
  final double coolness;
}
