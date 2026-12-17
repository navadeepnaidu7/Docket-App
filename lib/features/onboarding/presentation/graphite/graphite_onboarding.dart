import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/assets/app_assets.dart';
import '../../../../core/haptics/haptic_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/bounce_tap.dart';
import 'graphite_brands.dart';
import 'graphite_kit.dart';
import 'graphite_motion.dart';
import 'graphite_pages.dart';
import 'graphite_scenes.dart';

/// Onboarding in the language of a system setup sheet: a black page, one
/// graphite object acting out the feature, a white line running into grey
/// copy, and one solid button that never leaves its place.
///
/// Pages are a continuous value, so a swipe scrubs the dissolve directly and
/// the buttons release the same spring.
class GraphiteOnboarding extends StatefulWidget {
  const GraphiteOnboarding({
    super.key,
    required this.onSignIn,
    required this.onSkipSignIn,
  });

  final VoidCallback onSignIn;
  final VoidCallback onSkipSignIn;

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

  /// Nearest settled page. Only this rebuilds the controls.
  final ValueNotifier<int> _current = ValueNotifier<int>(0);
  int _target = 0;
  bool _lockTapped = false;
  bool _ready = false;
  double? _dragFrom;

  List<GraphitePage> get _slots => _frame.slots;
  int get _last => _slots.length - 1;

  @override
  void initState() {
    super.initState();
    _clock.addListener(_tick);
    _clock.repeat(min: 0, max: 86400, period: const Duration(days: 1));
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

  void _next() => _go(_target + 1);

  void _back() => _go(_target - 1);

  /// Drops the pages in between, so skipping is one dissolve to the end and
  /// Back returns to where the user left off.
  void _skip() {
    final int keep = math.max(_target, _page.value.ceil().clamp(0, _last));
    if (keep >= _last) return _go(_last);
    _frame
      ..slots = <GraphitePage>[..._slots.take(keep + 1), _slots.last]
      ..starts = <double?>[..._frame.starts.take(keep + 1), null];
    _go(_last);
  }

  void _dragUpdate(DragUpdateDetails d) {
    _dragFrom ??= _page.value;
    _page.stop();
    double next = _page.value - d.primaryDelta! / context.size!.width * 1.15;
    if (next < 0 || next > _last) {
      // Rubber band at either end.
      next = _page.value - d.primaryDelta! / context.size!.width * 0.25;
    }
    final double from = _dragFrom!.roundToDouble();
    _page.value = next.clamp(
      math.max(from - 1, -0.12),
      math.min(from + 1, _last + 0.12),
    );
  }

  void _dragEnd(DragEndDetails d) {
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
    _go(target, velocity: velocity.clamp(-4.0, 4.0));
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
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _current,
                                  builder: (_, int current, _) => _Controls(
                                    scene: _slots[current].scene,
                                    onNext: _next,
                                    onSkip: _skip,
                                    onSignIn: widget.onSignIn,
                                    onSkipSignIn: widget.onSkipSignIn,
                                  ),
                                ),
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
                                    onBack: _back,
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
            for (int i = 0; i < frame.slots.length; i++)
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
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final bool first = filled == 1;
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

/// One solid button and, under it, the way out as plain text. The button is
/// only as wide as what it says, and grows between labels from its centre.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.scene,
    required this.onNext,
    required this.onSkip,
    required this.onSignIn,
    required this.onSkipSignIn,
  });

  static const double button = 52;
  static const double gap = 6;
  static const double text = 44;
  static const double height = button + gap + text;

  final GraphiteScene scene;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final VoidCallback onSignIn;
  final VoidCallback onSkipSignIn;

  @override
  Widget build(BuildContext context) {
    final bool last = scene == GraphiteScene.ready;
    return Column(
      children: <Widget>[
        _PrimaryButton(
          label: switch (scene) {
            GraphiteScene.welcome => 'Get Started',
            GraphiteScene.ready => 'Continue with Google',
            _ => 'Continue',
          },
          leading: last
              ? SvgPicture.asset(
                  AppAssets.googleMark,
                  width: _PrimaryButton.mark,
                  height: _PrimaryButton.mark,
                  excludeFromSemantics: true,
                )
              : null,
          onTap: last ? onSignIn : onNext,
        ),
        const SizedBox(height: gap),
        _TextButton(
          label: last ? 'Not Now' : 'Skip',
          onTap: last ? onSkipSignIn : onSkip,
        ),
      ],
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.onTap,
    this.leading,
  });

  static const double mark = 20;
  static const double _markGap = 10;
  static const double _side = 34;
  static const double _least = 168;

  final String label;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = AppFonts.ui(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: Graphite.page,
    );
    final TextPainter measured = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final double content =
        measured.width + (leading == null ? 0 : mark + _markGap);
    measured.dispose();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = (content + _side * 2).clamp(_least, box.maxWidth);
        return Semantics(
          button: true,
          child: BounceTap(
            scaleFactor: 0.96,
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 520),
              curve: GraphiteMotion.out,
              width: width,
              height: _Controls.button,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Graphite.title,
                borderRadius: BorderRadius.circular(_Controls.button / 2),
              ),
              // Words keep their own size while the button opens or closes
              // around them, rather than being squeezed by it.
              child: OverflowBox(
                minWidth: 0,
                maxWidth: box.maxWidth,
                child: _Swap(
                  id: label,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (leading != null) ...<Widget>[
                            leading!,
                            const SizedBox(width: _markGap),
                          ],
                          Text(label, maxLines: 1, style: style),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: BounceTap(
        scaleFactor: 0.96,
        onTap: onTap,
        // The words are small; the target is not.
        child: Container(
          height: _Controls.text,
          width: 132,
          color: Colors.transparent,
          alignment: Alignment.center,
          child: _Swap(
            id: label,
            child: Text(
              label,
              maxLines: 1,
              style: AppFonts.ui(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.1,
                color: Graphite.body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Trades one label for the next through the flow's blur.
class _Swap extends StatelessWidget {
  const _Swap({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: const Interval(0.3, 1, curve: GraphiteMotion.out),
      switchOutCurve: const Interval(0.5, 1, curve: Curves.easeInOut),
      transitionBuilder: (Widget child, Animation<double> animation) =>
          AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, Widget? child) => _Resolve(
              amount: animation.value,
              rise: 0,
              sigma: 7,
              child: child!,
            ),
          ),
      child: KeyedSubtree(key: ValueKey<String>(id), child: child),
    );
  }
}
