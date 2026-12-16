import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/assets/app_assets.dart';
import 'paper_assets.dart';
import 'paper_motion.dart';
import 'paper_world.dart';

class _PaperPage {
  const _PaperPage(this.title, this.body);
  final String title;
  final String body;
}

const List<_PaperPage> _pages = <_PaperPage>[
  _PaperPage('Docket', 'Your passports, IDs and tickets, kept in one quiet place.'),
  _PaperPage('Locked to\nthis phone.', 'Passports, IDs and cards stay on this device, encrypted.'),
  _PaperPage('Every trip,\none place.', 'Trains, flights, buses and films from the apps you already book with.'),
  _PaperPage('Tap your\npassport.', 'Docket reads the chip and checks it has not been tampered with.'),
  _PaperPage('Sign in to\nDocket.', 'Your passes sync to your account. Your IDs stay on this phone.'),
];

const Color _ink = Color(0xFF16243A);
const Color _paper = Color(0xFFF6F0E4);

/// Onboarding told through a handmade paper sky. The app icon opens into the
/// diorama, the layers pop up like a book, and each swipe pans a camera across
/// it: further layers move less, and each scene's cut-outs rise from the
/// clouds as the camera arrives. Swiping scrubs every layer directly.
class PaperOnboarding extends StatefulWidget {
  const PaperOnboarding({
    super.key,
    required this.onSignIn,
    required this.onSkipSignIn,
  });

  final VoidCallback onSignIn;
  final VoidCallback onSkipSignIn;

  @override
  State<PaperOnboarding> createState() => _PaperOnboardingState();
}

class _PaperOnboardingState extends State<PaperOnboarding>
    with SingleTickerProviderStateMixin {
  final PageController _controller = PageController();
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  late final Ticker _ticker;

  final List<double?> _arrivals = List<double?>.filled(_pages.length, null);
  double _time = 0;
  double? _introStart;
  bool _ready = false;
  bool _assetsReady = false;
  bool _lockLanded = false;
  int _settledPage = 0;

  static const double _introLength = 2.3;

  double get _page {
    if (!_controller.hasClients || !_controller.position.haveDimensions) {
      return _settledPage.toDouble();
    }
    return _controller.page ?? 0;
  }

  double get _intro => _introStart == null ? 0 : _time - _introStart!;
  bool get _introDone => _intro >= _introLength;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      PaperAssets.precache(context).whenComplete(() => _assetsReady = true);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _controller.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    _time = elapsed.inMicroseconds / 1e6;
    // Waits for the layers to decode, but never holds the screen blank for
    // long on a slow device.
    if (_introStart == null) {
      if (!_assetsReady && _time < 1.5) return;
      _introStart = _time + 0.15;
    }
    if (MediaQuery.disableAnimationsOf(context) && !_introDone) {
      _introStart = _time - _introLength;
    }

    final double page = _page;
    for (int i = 0; i < _arrivals.length; i++) {
      final double gap = (page - i).abs();
      if (gap < 0.03 && _arrivals[i] == null) _arrivals[i] = _time;
      if (gap > 0.7) _arrivals[i] = null;
    }

    final int nearest = page.round();
    if ((page - nearest).abs() < 0.02 && nearest != _settledPage) {
      _settledPage = nearest;
      HapticFeedback.selectionClick();
    }

    final double? lockAt = _arrivals[1];
    if (lockAt == null) {
      _lockLanded = false;
    } else if (!_lockLanded && _time - lockAt > 0.42) {
      _lockLanded = true;
      HapticFeedback.lightImpact();
    }

    _frame.value++;
  }

  void _next() {
    final int target = math.min(_page.round() + 1, _pages.length - 1);
    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 900),
      curve: PaperMotion.settle,
    );
  }

  void _skipToSignIn() {
    _controller.animateToPage(
      _pages.length - 1,
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeInOutCubic,
    );
  }

  void _skipIntro() {
    if (_introStart != null && !_introDone) {
      _introStart = _time - _introLength;
    }
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets padding = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: _paper,
        body: ValueListenableBuilder<int>(
          valueListenable: _frame,
          builder: (BuildContext context, int _, Widget? _) {
            final PaperFrame frame = PaperFrame(
              page: _page,
              time: _time,
              intro: _introStart == null ? -1 : _intro,
              arrivals: _arrivals,
              reduceMotion: MediaQuery.disableAnimationsOf(context),
            );
            return LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final Size size = constraints.biggest;
                return Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _IconReveal(
                      intro: frame.intro,
                      size: size,
                      child: PaperWorld(frame: frame, safeTop: padding.top),
                    ),
                    _Copy(frame: frame, size: size),
                    // Gestures only: the visible world is drawn above from
                    // the controller's continuous page.
                    IgnorePointer(
                      ignoring: !_introDone,
                      child: PageView.builder(
                        controller: _controller,
                        itemCount: _pages.length,
                        physics: const PageScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        itemBuilder: (_, _) => const SizedBox.expand(),
                      ),
                    ),
                    _Controls(
                      frame: frame,
                      bottomInset: padding.bottom,
                      onNext: _next,
                      onSignIn: widget.onSignIn,
                      onSkipSignIn: widget.onSkipSignIn,
                    ),
                    _SkipButton(
                      frame: frame,
                      top: padding.top,
                      onTap: _skipToSignIn,
                    ),
                    if (!_introDone)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: _skipIntro,
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// The app icon on cream paper; its sky floods out to become the diorama.
class _IconReveal extends StatelessWidget {
  const _IconReveal({required this.intro, required this.size, required this.child});

  final double intro;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const double iconSize = 96;
    final double flood = PaperMotion.flood.transform(
      PaperMotion.window(intro, 0.45, 0.95),
    );
    if (flood >= 1) return child;

    final double appear = Curves.easeOutCubic.transform(
      PaperMotion.window(intro, 0, 0.4),
    );
    final Rect icon = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: iconSize * (0.92 + 0.08 * appear),
      height: iconSize * (0.92 + 0.08 * appear),
    );
    final Rect screen = Offset.zero & size;
    final Rect clip = Rect.lerp(icon, screen.inflate(2), flood)!;
    final double radius = iconSize * 0.225 * (1 - flood) +
        36 * math.sin(flood * math.pi);

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        const ColoredBox(color: _paper),
        if (flood > 0)
          ClipRRect(
            clipper: _RectClipper(clip, radius),
            child: child,
          ),
        Positioned.fromRect(
          rect: clip,
          child: Opacity(
            opacity: (appear * (1 - PaperMotion.window(intro, 0.5, 0.35))).clamp(0.0, 1.0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Image.asset(PaperAssets.appIcon, fit: BoxFit.cover),
            ),
          ),
        ),
      ],
    );
  }
}

class _RectClipper extends CustomClipper<RRect> {
  _RectClipper(this.rect, this.radius);

  final Rect rect;
  final double radius;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(rect, Radius.circular(radius));

  @override
  bool shouldReclip(_RectClipper old) => old.rect != rect || old.radius != radius;
}

/// Headline and line of copy, printed on the paper and carried with it.
class _Copy extends StatelessWidget {
  const _Copy({required this.frame, required this.size});

  final PaperFrame frame;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final double top = paperGroundTop(size) + size.width * 0.07;
    final double reveal = Curves.easeOutCubic.transform(
      PaperMotion.window(frame.intro, 1.45, 0.6),
    );
    final double bodyReveal = Curves.easeOutCubic.transform(
      PaperMotion.window(frame.intro, 1.6, 0.6),
    );
    return Stack(
      children: <Widget>[
        for (int i = 0; i < _pages.length; i++)
          if ((frame.page - i).abs() < 1)
            Positioned(
              left: 28 + (i - frame.page) * size.width * 0.9,
              top: top,
              width: size.width - 56,
              child: IgnorePointer(
                child: Opacity(
                  opacity: ((1 - (frame.page - i).abs() * 1.6).clamp(0.0, 1.0)) *
                      (i == 0 ? reveal : 1),
                  child: Transform.translate(
                    offset: Offset(0, (1 - reveal) * 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _pages[i].title,
                          style: GoogleFonts.instrumentSerif(
                            fontSize: i == 0 ? 64 : 44,
                            height: i == 0 ? 1.0 : 1.02,
                            letterSpacing: i == 0 ? -1.2 : -0.6,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Opacity(
                          opacity: i == 0 ? bodyReveal : 1,
                          child: Text(
                            _pages[i].body,
                            style: GoogleFonts.geist(
                              fontSize: 16,
                              height: 1.45,
                              color: _ink.withValues(alpha: 0.64),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.frame,
    required this.bottomInset,
    required this.onNext,
    required this.onSignIn,
    required this.onSkipSignIn,
  });

  final PaperFrame frame;
  final double bottomInset;
  final VoidCallback onNext;
  final VoidCallback onSignIn;
  final VoidCallback onSkipSignIn;

  @override
  Widget build(BuildContext context) {
    final double reveal = Curves.easeOutCubic.transform(
      PaperMotion.window(frame.intro, 1.75, 0.55),
    );
    final double signIn = ((frame.page - 3.5) * 2).clamp(0.0, 1.0);
    final int page = frame.page.round();
    return Positioned(
      left: 24,
      right: 24,
      bottom: bottomInset + 16,
      child: Opacity(
        opacity: reveal,
        child: Transform.translate(
          offset: Offset(0, (1 - reveal) * 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _Dots(page: frame.page, count: _pages.length),
              const SizedBox(height: 22),
              SizedBox(
                height: 112,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: <Widget>[
                    if (signIn < 1)
                      Opacity(
                        opacity: 1 - signIn,
                        child: IgnorePointer(
                          ignoring: signIn > 0.5,
                          child: _PressScale(
                            onTap: onNext,
                            child: Container(
                              height: 56,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _ink,
                                borderRadius: BorderRadius.circular(28),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: _ink.withValues(alpha: 0.22),
                                    blurRadius: 18,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: Text(
                                page == 0 ? 'Get started' : 'Continue',
                                style: GoogleFonts.geist(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: _paper,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (signIn > 0)
                      Opacity(
                        opacity: signIn,
                        child: Transform.translate(
                          offset: Offset(0, (1 - signIn) * 12),
                          child: IgnorePointer(
                            ignoring: signIn < 0.5,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _PressScale(
                                  onTap: onSignIn,
                                  child: SvgPicture.asset(
                                    AppAssets.googleSignInButton,
                                    height: 56,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: onSkipSignIn,
                                  style: TextButton.styleFrom(
                                    foregroundColor: _ink.withValues(alpha: 0.6),
                                  ),
                                  child: Text(
                                    'Not now',
                                    style: GoogleFonts.geist(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.page, required this.count});

  final double page;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        for (int i = 0; i < count; i++)
          Builder(
            builder: (BuildContext context) {
              final double on = PaperMotion.presence(page - i);
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: 6 + 14 * on,
                height: 6,
                decoration: BoxDecoration(
                  color: _ink.withValues(alpha: 0.18 + 0.72 * on),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.frame, required this.top, required this.onTap});

  final PaperFrame frame;
  final double top;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double show = (math.min(frame.page - 0.4, 3.4 - frame.page) * 3).clamp(0.0, 1.0);
    if (show <= 0) return const SizedBox.shrink();
    return Positioned(
      top: top + 6,
      right: 12,
      child: Opacity(
        opacity: show,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          child: Text(
            'Skip',
            style: GoogleFonts.geist(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              shadows: <Shadow>[
                Shadow(color: _ink.withValues(alpha: 0.35), blurRadius: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shrinks slightly under the finger, springs back on release.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: Duration(milliseconds: _down ? 90 : 260),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
