import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/haptics/haptic_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/bounce_tap.dart';
import 'graphite_account.dart';
import 'graphite_brands.dart';
import 'graphite_kit.dart';
import 'graphite_motion.dart';
import 'graphite_pages.dart';
import 'graphite_scenes.dart';

/// Onboarding in the language of a system setup sheet: a black page, one
/// graphite object acting out the feature, a white line running into grey
/// copy, and one solid button that follows the page turn.
///
/// Pages are a continuous value, so a swipe scrubs the dissolve directly and
/// the buttons release the same spring.
class GraphiteOnboarding extends StatefulWidget {
  const GraphiteOnboarding({
    super.key,
    required this.onSignIn,
    required this.onEnter,
  });

  final Future<bool> Function() onSignIn;
  final VoidCallback onEnter;

  @override
  State<GraphiteOnboarding> createState() => _GraphiteOnboardingState();
}

class _GraphiteOnboardingState extends State<GraphiteOnboarding>
    with TickerProviderStateMixin {
  static final SpringDescription _spring =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 780),
      );

  late final AnimationController _page = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _clock = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  final GraphiteFrame _frame = GraphiteFrame();

  /// Nearest page for Back handling and the progress indicator.
  final ValueNotifier<int> _current = ValueNotifier<int>(0);
  int _target = 0;
  bool _lockTapped = false;
  bool _ready = false;
  double? _dragFrom;

  List<GraphitePage> get _slots => _frame.slots;
  int get _last => _slots.length - 1;
  int get _account => _last - 1;
  bool _signingIn = false;
  bool _signedIn = false;

  // Only an explicit choice can unlock the celebration.
  int get _swipeLimit => _target == _last ? _last : _account;

  @override
  void initState() {
    super.initState();
    _clock.addListener(_tick);
    _resumeClock();
    GraphiteBrand.precache();
    _open();
  }

  /// Holds the black opening frame until the bundled face is decoded. Painted
  /// labels cache their layout, and recolouring copy while its font changes
  /// underneath trips a framework assertion, so neither may start early.
  Future<void> _open() async {
    for (final FontWeight weight in const <FontWeight>[
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ]) {
      AppFonts.ui(fontWeight: weight);
    }
    try {
      await GoogleFonts.pendingFonts().timeout(const Duration(seconds: 1));
    } catch (_) {
      // A missing face falls back to the system one; never block on it.
    }
    if (!mounted) return;
    setState(() => _ready = true);
    if (_frame.reduceMotion) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _frame.reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _page.dispose();
    _clock.dispose();
    _reveal.dispose();
    _current.dispose();
    super.dispose();
  }

  void _resumeClock() {
    if (!_clock.isAnimating) {
      _clock.repeat(min: 0, max: 86400, period: const Duration(days: 1));
    }
  }

  void _tick() {
    if (!_ready) return;
    _frame
      ..time = _clock.value
      ..page = _page.value.clamp(0.0, _last.toDouble())
      ..reveal = Curves.linear.transform((_reveal.value / 0.7).clamp(0.0, 1.0));

    for (int i = 0; i < _slots.length; i++) {
      final double gap = (_frame.page - i).abs();
      // Starts while the page is still resolving, so nothing sits idle.
      if (gap < 0.45) _frame.starts[i] ??= _frame.time + (i == 0 ? 0.2 : 0);
      if (gap > 0.98) _frame.starts[i] = null;
    }

    final int near = _frame.page.round();
    if (near != _current.value) _current.value = near;
    if (near == _account && !_page.isAnimating && _dragFrom == null) {
      _clock.stop();
    }

    // The one haptic that belongs to an illustration: the lock closing.
    if (_slots[near].scene == GraphiteScene.onDevice &&
        !_frame.reduceMotion &&
        !_lockTapped &&
        _frame.elapsed(near) > 2.78) {
      _lockTapped = true;
      HapticService.impact();
    }
  }

  void _go(int target, {double velocity = 0}) {
    _resumeClock();
    _target = target.clamp(0, _last);
    if (_frame.reduceMotion) {
      _page.animateTo(
        _target.toDouble(),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
      return;
    }
    _page.animateWith(
      SpringSimulation(
        _spring,
        _page.value,
        _target.toDouble(),
        velocity,
        tolerance: const Tolerance(distance: 0.0005, velocity: 0.001),
      ),
    );
  }

  void _next() => _go(math.min(_target + 1, _account));

  void _back() {
    if (!_signingIn && !_signedIn) _go(_target - 1);
  }

  // Keep the account decision and the celebration separate, even on Skip.
  void _skip() {
    final int keep = math.max(_target, _page.value.ceil().clamp(0, _account));
    if (keep >= _account) return _go(_account);
    final int account = _account;
    _frame
      ..slots = <GraphitePage>[
        ..._slots.take(keep + 1),
        ..._slots.skip(account),
      ]
      ..starts = <double?>[..._frame.starts.take(keep + 1), null, null];
    _go(_account);
  }

  Future<void> _signIn() async {
    if (_signingIn || _target != _account) return;
    setState(() => _signingIn = true);
    try {
      final bool success = await widget.onSignIn();
      if (!mounted || !success) return;
      _signedIn = true;
      _go(_last);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  void _guest() {
    if (!_signingIn && _target == _account) _go(_last);
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (_signingIn || _signedIn) return;
    _resumeClock();
    _dragFrom ??= _page.value;
    _page.stop();
    double next = _page.value - d.primaryDelta! / context.size!.width * 1.15;
    if (next < 0 || next > _swipeLimit) {
      // Rubber band at either end.
      next = _page.value - d.primaryDelta! / context.size!.width * 0.25;
    }
    final double from = _dragFrom!.roundToDouble();
    _page.value = next.clamp(
      math.max(from - 1, -0.12),
      math.min(from + 1, _swipeLimit.toDouble()),
    );
  }

  void _dragEnd(DragEndDetails d) {
    if (_signingIn || _signedIn) return;
    final double velocity = -(d.primaryVelocity ?? 0) / context.size!.width;
    final int from = (_dragFrom ?? _page.value).round();
    _dragFrom = null;
    // A flick commits wherever it ends; otherwise past a third of the way.
    int target = from;
    final double moved = _page.value - from;
    if (velocity.abs() > 0.8) {
      if (velocity.sign == moved.sign || moved == 0) {
        target = from + velocity.sign.toInt();
      }
    } else if (moved.abs() > 0.33) {
      target = from + moved.sign.toInt();
    }
    final int limit = _swipeLimit;
    _go(
      math.min(target, limit),
      velocity: target > limit ? 0 : velocity.clamp(-4.0, 4.0),
    );
  }

  static TextStyle _copyStyle(Color color, FontWeight weight) => AppFonts.ui(
    fontSize: 22,
    height: 1.32,
    letterSpacing: -0.35,
    fontWeight: weight,
    color: color,
  );

  double _copyHeight(double width, TextScaler scaler) {
    double tallest = 0;
    for (final GraphitePage page in graphitePages) {
      if (page.scene == GraphiteScene.account ||
          page.scene == GraphiteScene.ready) {
        continue;
      }
      final TextPainter p = TextPainter(
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        text: TextSpan(
          children: <InlineSpan>[
            TextSpan(
              text: '${page.title}\n',
              style: _copyStyle(Graphite.title, FontWeight.w700),
            ),
            TextSpan(
              text: page.body.map((GraphiteRun r) => r.text).join(),
              style: _copyStyle(Graphite.body, FontWeight.w400),
            ),
          ],
        ),
      )..layout(maxWidth: width);
      tallest = math.max(tallest, p.height);
      p.dispose();
    }
    return tallest;
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets inset = MediaQuery.paddingOf(context);
    final TextScaler scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.35);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: ValueListenableBuilder<int>(
        valueListenable: _current,
        builder: (BuildContext context, int current, Widget? child) => PopScope(
          canPop: current == 0,
          onPopInvokedWithResult: (bool didPop, _) {
            if (!didPop) _back();
          },
          child: child!,
        ),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: scaler),
          child: Scaffold(
            backgroundColor: Graphite.page,
            body: !_ready
                ? const SizedBox.expand()
                : LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints box) {
                      final Size size = box.biggest;
                      final double margin = math.max(28, size.width * 0.093);
                      final double copyWidth = size.width - margin * 2;
                      final double controlsTop =
                          size.height - inset.bottom - 24 - _Controls.height;
                      final double copyHeight = _copyHeight(copyWidth, scaler);
                      final double stageTop = inset.top + 62;
                      // The copy keeps one top edge on every page. Short screens
                      // and large text give up illustration before they give up
                      // words.
                      final double copyTop = math.max(
                        stageTop + 120,
                        controlsTop -
                            math.min(40, size.height * 0.04) -
                            copyHeight,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: _dragUpdate,
                        onHorizontalDragEnd: _dragEnd,
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: AnimatedBuilder(
                                animation: _page,
                                builder: (_, child) {
                                  final double progress =
                                      _page.value - _account;
                                  if (progress <= 0) return child!;
                                  return Padding(
                                    padding: EdgeInsets.only(
                                      top: stageTop,
                                      bottom: inset.bottom + 24,
                                    ),
                                    child: _Completion(
                                      frame: _frame,
                                      clock: _clock,
                                      progress: progress,
                                      onEnter: widget.onEnter,
                                    ),
                                  );
                                },
                                child: ExcludeSemantics(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: GraphiteStagePainter(
                                        frame: _frame,
                                        region: Rect.fromLTRB(
                                          0,
                                          stageTop,
                                          size.width,
                                          copyTop - 16,
                                        ),
                                        repaint: _clock,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: margin,
                              right: margin,
                              top: copyTop,
                              height: math.max(0, controlsTop - 12 - copyTop),
                              child: _Copy(
                                frame: _frame,
                                clock: _clock,
                                reveal: _reveal,
                                style: _copyStyle,
                              ),
                            ),
                            Positioned(
                              left: margin,
                              right: margin,
                              top: controlsTop,
                              height: _Controls.height,
                              child: _Entrance(
                                animation: _reveal,
                                begin: 0.45,
                                child: _Controls(
                                  width: math.min(420, copyWidth),
                                  page: _page,
                                  frame: _frame,
                                  onNext: _next,
                                  onSkip: _skip,
                                ),
                              ),
                            ),
                            Positioned.fill(
                              top: stageTop,
                              bottom: inset.bottom + 12,
                              child: AnimatedBuilder(
                                animation: _page,
                                child: GraphiteAccount(
                                  page: _slots[_account],
                                  busy: _signingIn,
                                  onSignIn: _signIn,
                                  onGuest: _guest,
                                ),
                                builder: (_, child) {
                                  final double distance =
                                      (_page.value - _account).abs();
                                  if (distance >= 0.5) {
                                    return const SizedBox.shrink();
                                  }
                                  return _Resolve(
                                    amount:
                                        1 -
                                        GraphiteMotion.smoothstep(
                                          0.03,
                                          0.5,
                                          distance,
                                        ),
                                    rise: _frame.reduceMotion ? 0 : 12,
                                    child: child!,
                                  );
                                },
                              ),
                            ),
                            Positioned(
                              left: 16,
                              right: 16,
                              top: inset.top + 8,
                              height: 44,
                              child: _Entrance(
                                animation: _reveal,
                                begin: 0.45,
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _current,
                                  builder: (_, int current, _) => _TopBar(
                                    count: graphitePages.length,
                                    filled:
                                        graphitePages.indexOf(_slots[current]) +
                                        1,
                                    onBack: _signedIn || _signingIn
                                        ? null
                                        : _back,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// Fade, blur and a short rise.
class _Resolve extends StatelessWidget {
  const _Resolve({
    required this.amount,
    required this.child,
    this.rise = 10,
    this.sigma = 9,
  });

  final double amount;
  final double rise;
  final double sigma;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double a = amount.clamp(0.0, 1.0);
    final double blur = (1 - a) * sigma;
    return Opacity(
      opacity: a,
      child: Transform.translate(
        offset: Offset(0, (1 - a) * rise),
        child: ImageFiltered(
          enabled: blur > 0.1,
          imageFilter: ui.ImageFilter.blur(
            sigmaX: blur,
            sigmaY: blur,
            tileMode: TileMode.decal,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Entrance extends StatelessWidget {
  const _Entrance({
    required this.animation,
    required this.begin,
    required this.child,
  });

  final Animation<double> animation;
  final double begin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, Widget? child) => _Resolve(
        amount: GraphiteMotion.at(animation.value, begin, 1 - begin),
        child: child!,
      ),
    );
  }
}

/// Title and body as one block that resolves together. Cued words brighten
/// with the illustration.
class _Copy extends StatelessWidget {
  const _Copy({
    required this.frame,
    required this.clock,
    required this.reveal,
    required this.style,
  });

  final GraphiteFrame frame;
  final Animation<double> clock;
  final Animation<double> reveal;
  final TextStyle Function(Color, FontWeight) style;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: clock,
      builder: (BuildContext context, _) {
        return Stack(
          children: <Widget>[
            for (int i = 0; i < frame.slots.length - 2; i++)
              if ((frame.page - i).abs() < 0.62) _page(i),
          ],
        );
      },
    );
  }

  Widget _page(int i) {
    final GraphitePage page = frame.slots[i];
    final double d = i - frame.page;
    // Leaves quickly, arrives once the old words are gone.
    final double near = 1 - GraphiteMotion.smoothstep(0.06, 0.44, d.abs());
    return Positioned.fill(
      child: ExcludeSemantics(
        excluding: d.abs() > 0.5,
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: _Resolve(
            amount: near * GraphiteMotion.at(reveal.value, 0.25, 0.65),
            rise: d >= 0 ? 16 : -16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    page.title,
                    style: style(Graphite.title, FontWeight.w700),
                  ),
                ),
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      for (final GraphiteRun run in page.body)
                        TextSpan(
                          text: run.text,
                          style: style(
                            Color.lerp(
                              Graphite.body,
                              Graphite.title,
                              _lit(i, run.cue),
                            )!,
                            FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Cued words stay lit once reached, including through replays.
  double _lit(int slot, double? cue) {
    if (cue == null) return 0;
    if (frame.reduceMotion) return 1;
    return GraphiteMotion.at(
      frame.elapsed(slot),
      cue,
      0.7,
      GraphiteMotion.inOut,
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.count,
    required this.filled,
    required this.onBack,
  });

  final int count;
  final int filled;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final bool first = filled == 1 || onBack == null;
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Align(
          alignment: Alignment.centerLeft,
          child: IgnorePointer(
            ignoring: first,
            child: ExcludeSemantics(
              excluding: first,
              child: AnimatedOpacity(
                opacity: first ? 0 : 1,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOut,
                child: Semantics(
                  button: true,
                  label: 'Back',
                  child: BounceTap(
                    onTap: onBack,
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF181818),
                        border: Border.all(color: const Color(0xFF2B2B2C)),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.only(right: 2),
                        child: Icon(
                          CupertinoIcons.chevron_left,
                          size: 21,
                          color: Graphite.title,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Filled one at a time, like a passcode being entered.
        Semantics(
          label: 'Step $filled of $count',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (int i = 0; i < count; i++)
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: i < filled ? 1 : 0),
                  duration: const Duration(milliseconds: 420),
                  curve: GraphiteMotion.out,
                  builder: (_, double on, _) => Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.lerp(
                        const Color(0xFF323234),
                        const Color(0xFFAEAEB2),
                        on,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Keep the check, heading and action together. The illustration gives up
/// space first on short displays or when the title needs more room.
class _Completion extends StatelessWidget {
  const _Completion({
    required this.frame,
    required this.clock,
    required this.progress,
    required this.onEnter,
  });

  final GraphiteFrame frame;
  final Animation<double> clock;
  final double progress;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final double pageFade = GraphiteMotion.smoothstep(0.5, 0.97, progress);
    final Widget heading = Semantics(
      container: true,
      header: true,
      child: Text(
        frame.slots.last.title,
        style: graphiteHeading,
        textAlign: TextAlign.center,
      ),
    );

    // Reserve both positions so revealing the copy never shifts the ring.
    Widget actions(double title, double button) => Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _Resolve(
          amount: title,
          rise: frame.reduceMotion ? 0 : 12,
          child: heading,
        ),
        const SizedBox(height: 30),
        SizedBox.fromSize(
          size: _EnterButton.size,
          child: button == 0
              ? null
              : _EnterButton(progress: button, onEnter: onEnter),
        ),
      ],
    );

    return Align(
      alignment: const Alignment(0, -0.32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: GraphiteStagePainter.designWidth,
                maxHeight: GraphiteStagePainter.designHeight,
              ),
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: GraphiteStagePainter(frame: frame, repaint: clock),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: AnimatedBuilder(
              animation: clock,
              // Reuse the settled controls while the ring continues to glow.
              child: actions(1, 1),
              builder: (_, settled) {
                if (frame.reduceMotion) {
                  return Opacity(
                    opacity: pageFade,
                    child: IgnorePointer(
                      ignoring: pageFade == 0,
                      child: settled,
                    ),
                  );
                }
                final double elapsed =
                    frame.elapsed(frame.slots.length - 1) -
                    GraphiteMotion.checkEnd;
                final double button =
                    pageFade *
                    GraphiteMotion.at(elapsed, 0.18, 0.60, Curves.linear);
                if (button == 1) return settled!;
                return actions(
                  pageFade * GraphiteMotion.at(elapsed, 0, 0.52),
                  button,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The arrow starts in the centre, then travels with the right edge as
/// the capsule opens. The label and the arrow share a single tap target.
class _EnterButton extends StatelessWidget {
  const _EnterButton({required this.progress, required this.onEnter});

  static const Size size = Size(226, 56);

  final double progress;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final double appear = GraphiteMotion.at(progress, 0, 0.42);
    final double open = GraphiteMotion.at(progress, 0.08, 0.92);
    final double label = GraphiteMotion.at(progress, 0.28, 0.68);
    final bool enabled = label > 0.8;
    final Widget pill = Container(
      width: GraphiteMotion.mix(size.height, size.width, open),
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        color: Graphite.title,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (label > 0)
            Positioned.fill(
              left: 18,
              right: 50,
              child: _Resolve(
                amount: label,
                rise: 0,
                sigma: 5,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Enter Docket',
                    style: AppFonts.ui(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: Graphite.page,
                    ),
                  ),
                ),
              ),
            ),
          const Positioned(
            right: 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Graphite.page,
              ),
              child: SizedBox.square(
                dimension: 42,
                child: Icon(
                  CupertinoIcons.arrow_right,
                  color: Graphite.title,
                  size: 22,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return IgnorePointer(
      ignoring: !enabled,
      child: ExcludeSemantics(
        excluding: !enabled,
        child: Semantics(
          button: true,
          child: BounceTap(
            onTap: onEnter,
            child: Opacity(
              opacity: appear,
              child: Transform.scale(
                scale: GraphiteMotion.mix(0.78, 1, appear),
                child: Center(child: pill),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Get Started moves right to make room for Skip on the feature pages.
/// The account page owns its own actions.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.width,
    required this.page,
    required this.frame,
    required this.onNext,
    required this.onSkip,
  });

  static const double height = 102;
  final double width;
  final Animation<double> page;
  final GraphiteFrame frame;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final double compact = math.min(144, width * 0.62);
    return Center(
      child: SizedBox(
        width: width,
        child: AnimatedBuilder(
          animation: page,
          builder: (BuildContext context, _) {
            final int account = frame.slots.length - 2;
            final double position = frame.reduceMotion
                ? page.value.roundToDouble()
                : page.value;
            final double distance = account - position;
            if (distance <= 0.5) return const SizedBox.shrink();
            final double row = GraphiteMotion.smoothstep(0.02, 0.98, position);
            final double reveal = GraphiteMotion.smoothstep(0.5, 0.95, row);
            final double buttonWidth = GraphiteMotion.mix(
              math.min(212, width),
              compact,
              row,
            );
            final double center = GraphiteMotion.mix(
              width / 2,
              width - compact / 2,
              row,
            );

            return _Resolve(
              amount: GraphiteMotion.smoothstep(0.5, 0.97, distance),
              rise: frame.reduceMotion ? 0 : 10,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (reveal > 0)
                    Positioned(
                      left: 10 * (1 - reveal),
                      child: Opacity(
                        opacity: reveal,
                        child: GraphiteTextAction(label: 'Skip', onTap: onSkip),
                      ),
                    ),
                  Positioned(
                    key: const ValueKey<String>('primary'),
                    left: center - buttonWidth / 2,
                    width: buttonWidth,
                    child: GraphiteButton(
                      onTap: onNext,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          if (row < 0.8)
                            _Label(
                              weight: 1 - row,
                              child: const Text('Get Started'),
                            ),
                          if (row > 0.2)
                            _Label(weight: row, child: const Text('Continue')),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Keep the lettering on the page spring, even if a drag stops mid-turn.
class _Label extends StatelessWidget {
  const _Label({required this.weight, required this.child});

  final double weight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      excluding: weight < 0.5,
      child: _Resolve(
        amount: GraphiteMotion.smoothstep(0.2, 0.78, weight),
        rise: 0,
        sigma: 5,
        child: FittedBox(fit: BoxFit.scaleDown, child: child),
      ),
    );
  }
}
