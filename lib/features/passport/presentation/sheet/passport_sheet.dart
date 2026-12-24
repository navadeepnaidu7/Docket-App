import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/haptics/haptic_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/bounce_tap.dart';
import '../../../onboarding/presentation/graphite/graphite_motion.dart';
import 'passport_stage.dart';

/// A run of body copy. A [cue] in seconds turns it white when the picture
/// does what it says.
class SheetRun {
  const SheetRun(this.text, [this.cue]);

  final String text;
  final double? cue;
}

abstract final class _Ink {
  static const Color title = Color(0xFFFFFFFF);
  static const Color body = Color(0xFF98989D);
  static const Color danger = Color(0xFFFF6961);
}

/// Adding a passport the way a system setup sheet does it: the object on a
/// black page, a short title and a line under it, the answer, and a button
/// only when the step needs one. The way out is a link, not a second button.
///
/// Always dark, in both app themes.
class PassportSheet extends StatefulWidget {
  const PassportSheet({
    super.key,
    required this.stage,
    required this.copyKey,
    required this.title,
    required this.body,
    required this.onBack,
    this.primaryLabel,
    this.onPrimary,
    this.input,
    this.inputHeight = 0,
    this.error,
    this.linkLabel,
    this.onLink,
    this.canPop = false,
  });

  final PassportStage stage;

  /// Changes whenever the words do, so they can cross through blur.
  final String copyKey;
  final String title;
  final List<SheetRun> body;

  /// The answer for this step, laid out under the words.
  final Widget? input;

  /// Space kept for [input].
  final double inputHeight;
  final String? error;

  final VoidCallback onBack;

  /// True when back should leave the screen rather than unwind a step.
  final bool canPop;

  /// Null hides the button: some steps go on by themselves.
  final String? primaryLabel;
  final VoidCallback? onPrimary;

  /// The quieter way, under the words.
  final String? linkLabel;
  final VoidCallback? onLink;

  static TextStyle titleStyle() => AppFonts.ui(
    fontSize: 21,
    height: 1.25,
    letterSpacing: -0.35,
    fontWeight: FontWeight.w600,
    color: _Ink.title,
  );

  static TextStyle bodyStyle(Color color) => AppFonts.ui(
    fontSize: 16,
    height: 1.38,
    letterSpacing: -0.15,
    fontWeight: FontWeight.w400,
    color: color,
  );

  @override
  State<PassportSheet> createState() => _PassportSheetState();
}

class _PassportSheetState extends State<PassportSheet>
    with TickerProviderStateMixin {
  late final AnimationController _clock = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// The copy key on screen, so outgoing words stop following the clock.
  final ValueNotifier<String> _live = ValueNotifier<String>('');

  @override
  void initState() {
    super.initState();
    _live.value = widget.copyKey;
    _clock.addListener(_tick);
    _reveal.addListener(_wakeClock);
    widget.stage.onWake = _wakeClock;
    _wakeClock();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduce = MediaQuery.disableAnimationsOf(context);
    widget.stage.reduceMotion = reduce;
    if (reduce) {
      _reveal.value = 1;
    } else if (_reveal.isDismissed) {
      _reveal.forward();
    }
    _wakeClock();
  }

  @override
  void didUpdateWidget(PassportSheet old) {
    super.didUpdateWidget(old);
    if (!identical(old.stage, widget.stage)) {
      old.stage.onWake = null;
      widget.stage.onWake = _wakeClock;
    }
    _live.value = widget.copyKey;
    _wakeClock();
  }

  @override
  void dispose() {
    if (widget.stage.onWake == _wakeClock) {
      widget.stage.onWake = null;
    }
    _reveal.removeListener(_wakeClock);
    _clock.dispose();
    _reveal.dispose();
    _live.dispose();
    super.dispose();
  }

  void _wakeClock() {
    if (!_clock.isAnimating) {
      final double start = _clock.value;
      _clock.repeat(
        min: start,
        max: start + 86400,
        period: const Duration(days: 1),
      );
    }
  }

  void _tick() {
    widget.stage
      ..reveal = _reveal.value
      ..advance(_clock.value);
    if (widget.stage.isSettled && _clock.isAnimating) {
      _clock.stop(canceled: false);
    }
  }

  double _textHeight(double width, TextScaler scaler) {
    final TextPainter p = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      text: TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: '${widget.title}\n',
            style: PassportSheet.titleStyle(),
          ),
          TextSpan(
            text: widget.body.map((SheetRun r) => r.text).join(),
            style: PassportSheet.bodyStyle(_Ink.body),
          ),
        ],
      ),
    )..layout(maxWidth: width);
    final double h = p.height;
    p.dispose();
    return h;
  }

  void _back() {
    HapticService.select();
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final TextScaler scaler = mq.textScaler.clamp(maxScaleFactor: 1.3);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: PopScope(
        canPop: widget.canPop,
        onPopInvokedWithResult: (bool didPop, _) {
          if (!didPop) _back();
        },
        child: Theme(
          data: AppTheme.darkTheme,
          child: MediaQuery(
            data: mq.copyWith(textScaler: scaler),
            child: Scaffold(
              backgroundColor: PassportInk.page,
              resizeToAvoidBottomInset: false,
              body: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) =>
                    _layout(context, box.biggest, scaler),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const double _link = 44;
  static const double _errorLane = 26;

  Widget _layout(BuildContext context, Size size, TextScaler scaler) {
    final EdgeInsets inset = MediaQuery.paddingOf(context);
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final double margin = math.max(28, size.width * 0.085);
    final double width = size.width - margin * 2;

    final double buttonTop =
        (keyboard > 0
            ? size.height - keyboard - 10
            : size.height - math.max(inset.bottom, 12) - 22) -
        _PrimaryButton.height;

    // A floor on the words' height, so steps of a kind share edges: a title
    // and a line above an answer, a title and two lines otherwise.
    final double text = math.max(
      _textHeight(width, scaler),
      scaler.scale(21) * 1.25 +
          scaler.scale(16) * 1.38 * (widget.input == null ? 2 : 1),
    );
    final double link = widget.linkLabel == null ? 10 : _link;
    final double block =
        text +
        link +
        (widget.input == null ? 0 : widget.inputHeight + 8 + _errorLane);

    // The picture takes the top of the screen; when the answer or the
    // keyboard needs the room, it gives way first.
    final double stageTop = inset.top + 56;
    final double natural = stageTop + math.min(size.height * 0.42, 360);
    final double stageBottom = math.max(
      stageTop,
      math.min(natural, buttonTop - 18 - block),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: stageBottom),
      duration: const Duration(milliseconds: 520),
      curve: GraphiteMotion.out,
      builder: (BuildContext context, double bottom, _) {
        final double textTop = bottom + 6;
        final double inputTop = textTop + text + link + 8;
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: PassportStagePainter(
                      stage: widget.stage,
                      region: Rect.fromLTRB(0, stageTop, size.width, bottom),
                      repaint: _clock,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: margin,
              right: margin,
              top: textTop,
              height: text,
              child: _Swap(
                id: widget.copyKey,
                rise: 10,
                child: _Copy(
                  copyKey: widget.copyKey,
                  live: _live,
                  title: widget.title,
                  body: widget.body,
                  stage: widget.stage,
                  clock: _clock,
                ),
              ),
            ),
            Positioned(
              left: margin - 2,
              top: textTop + text,
              height: link,
              right: margin,
              child: _Swap(
                id: '${widget.copyKey}:${widget.linkLabel}',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: widget.linkLabel == null
                      ? const SizedBox.shrink()
                      : _Link(label: widget.linkLabel!, onTap: widget.onLink),
                ),
              ),
            ),
            if (widget.input != null)
              Positioned(
                left: margin,
                right: margin,
                top: inputTop,
                height: widget.inputHeight,
                child: _Swap(
                  id: widget.copyKey,
                  rise: 10,
                  loose: true,
                  child: widget.input!,
                ),
              ),
            if (widget.input != null)
              Positioned(
                left: margin,
                right: margin,
                top: inputTop + widget.inputHeight,
                height: _errorLane,
                child: AnimatedOpacity(
                  opacity: widget.error == null ? 0 : 1,
                  duration: const Duration(milliseconds: 220),
                  child: Text(
                    widget.error ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.ui(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: _Ink.danger,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: margin,
              right: margin,
              top: buttonTop,
              height: _PrimaryButton.height,
              child: _Swap(
                id: widget.primaryLabel == null ? '' : 'button',
                child: widget.primaryLabel == null
                    ? const SizedBox.shrink()
                    : Center(
                        child: _PrimaryButton(
                          label: widget.primaryLabel!,
                          onTap: widget.onPrimary,
                        ),
                      ),
              ),
            ),
            Positioned(
              left: 16,
              top: inset.top + 8,
              width: 44,
              height: 44,
              child: _BackButton(onTap: _back),
            ),
          ],
        );
      },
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

/// Trades one child for the next through blur: the old leaves before the new
/// arrives, so two sets of words never sit on top of each other.
class _Swap extends StatelessWidget {
  const _Swap({
    required this.id,
    required this.child,
    this.rise = 0,
    this.loose = false,
  });

  final String id;
  final double rise;

  /// Lets each child keep its own height, so an answer on its way out is not
  /// squeezed into the space the next one needs.
  final bool loose;
  final Widget child;

  Widget _fit(Widget child) => !loose
      ? child
      : ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: 0,
            maxHeight: double.infinity,
            child: child,
          ),
        );

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? const Duration(milliseconds: 120)
          : const Duration(milliseconds: 460),
      switchInCurve: const Interval(0.35, 1, curve: GraphiteMotion.out),
      switchOutCurve: const Interval(0.55, 1, curve: Curves.easeInOut),
      layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
        alignment: Alignment.topLeft,
        fit: StackFit.expand,
        children: <Widget>[
          for (final Widget child in previous)
            IgnorePointer(
              child: ExcludeFocus(child: ExcludeSemantics(child: _fit(child))),
            ),
          if (current != null) _fit(current),
        ],
      ),
      transitionBuilder: (Widget child, Animation<double> animation) =>
          AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, Widget? child) => _Resolve(
              amount: animation.value,
              rise: rise,
              sigma: 8,
              child: child!,
            ),
          ),
      child: KeyedSubtree(key: ValueKey<String>(id), child: child),
    );
  }
}

/// Title and body as one paragraph. Cued words brighten with the picture and
/// stay lit.
class _Copy extends StatefulWidget {
  const _Copy({
    required this.copyKey,
    required this.live,
    required this.title,
    required this.body,
    required this.stage,
    required this.clock,
  });

  final String copyKey;
  final ValueNotifier<String> live;
  final String title;
  final List<SheetRun> body;
  final PassportStage stage;
  final Animation<double> clock;

  @override
  State<_Copy> createState() => _CopyState();
}

class _CopyState extends State<_Copy> {
  late List<double> _lit = List<double>.filled(widget.body.length, 0);

  double _cue(int i) {
    final double? cue = widget.body[i].cue;
    if (cue == null) return 0;
    if (widget.stage.reduceMotion) return 1;
    return GraphiteMotion.at(
      widget.stage.elapsed,
      cue,
      0.7,
      GraphiteMotion.inOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.clock,
      builder: (BuildContext context, _) {
        // Copy on its way out keeps the light it had.
        if (widget.live.value == widget.copyKey) {
          _lit = <double>[
            for (int i = 0; i < widget.body.length; i++)
              math.max(_lit[i], _cue(i)),
          ];
        }
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Semantics(
            container: true,
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(
                    text: '${widget.title}\n',
                    style: PassportSheet.titleStyle(),
                  ),
                  for (int i = 0; i < widget.body.length; i++)
                    TextSpan(
                      text: widget.body[i].text,
                      style: PassportSheet.bodyStyle(
                        Color.lerp(_Ink.body, _Ink.title, _lit[i])!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Back',
      child: BounceTap(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF1C1C1E),
            border: Border.all(color: const Color(0xFF2B2B2C)),
          ),
          child: const Padding(
            padding: EdgeInsets.only(right: 2),
            child: Icon(
              CupertinoIcons.chevron_left,
              size: 20,
              color: _Ink.title,
            ),
          ),
        ),
      ),
    );
  }
}

/// The quieter choice, set as a link under the words.
class _Link extends StatelessWidget {
  const _Link({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                HapticService.select();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: Text(
            label,
            maxLines: 1,
            style: AppFonts.ui(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.1,
              color: AppTheme.accentOf(Brightness.dark),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onTap});

  static const double height = 52;
  static const double _side = 34;
  static const double _least = 168;

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = AppFonts.ui(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: PassportInk.page,
    );
    final TextPainter measured = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final double content = measured.width;
    measured.dispose();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = (content + _side * 2).clamp(_least, box.maxWidth);
        return Semantics(
          button: true,
          enabled: onTap != null,
          child: BounceTap(
            scaleFactor: 0.96,
            onTap: onTap,
            child: AnimatedOpacity(
              opacity: onTap == null ? 0.4 : 1,
              duration: const Duration(milliseconds: 200),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 520),
                curve: GraphiteMotion.out,
                width: width,
                height: height,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: _Ink.title,
                  borderRadius: BorderRadius.circular(height / 2),
                ),
                // Words keep their own size while the button opens or closes
                // around them.
                child: OverflowBox(
                  minWidth: 0,
                  maxWidth: box.maxWidth,
                  child: _Swap(
                    id: label,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(label, maxLines: 1, style: style),
                        ),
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

/// The review: grey labels, white values, hairlines. No card behind it, the
/// page itself is the surface.
class PassportReviewList extends StatelessWidget {
  const PassportReviewList({
    super.key,
    required this.rows,
    required this.onEdit,
    this.chipVerified = false,
  });

  static const double rowHeight = 46;

  static double heightFor(int rows, {required bool chipVerified}) =>
      rows * rowHeight + (chipVerified ? 34 : 0);

  /// Step id, label and value.
  final List<(String, String, String)> rows;
  final void Function(String stepId) onEdit;
  final bool chipVerified;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (chipVerified)
          SizedBox(
            height: 34,
            child: Row(
              children: <Widget>[
                const Icon(
                  CupertinoIcons.checkmark_seal_fill,
                  size: 16,
                  color: _Ink.title,
                ),
                const SizedBox(width: 8),
                Text(
                  'Read from the chip',
                  style: AppFonts.ui(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: _Ink.body,
                  ),
                ),
              ],
            ),
          ),
        for (int i = 0; i < rows.length; i++)
          _ReviewRow(
            label: rows[i].$2,
            value: rows[i].$3,
            first: i == 0,
            onTap: () {
              HapticService.select();
              onEdit(rows[i].$1);
            },
          ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.label,
    required this.value,
    required this.first,
    required this.onTap,
  });

  final String label;
  final String value;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool missing = value.trim().isEmpty;
    return Semantics(
      button: true,
      label: '$label, ${missing ? 'not added' : value}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: PassportReviewList.rowHeight,
          decoration: BoxDecoration(
            border: Border(
              top: first
                  ? BorderSide.none
                  : const BorderSide(color: Color(0xFF232325), width: 0.5),
            ),
          ),
          child: Row(
            children: <Widget>[
              Text(
                label,
                style: AppFonts.ui(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: _Ink.body,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  missing ? 'Add' : value,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.ui(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: missing ? const Color(0xFF636366) : _Ink.title,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
