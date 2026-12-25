import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/format/date_names.dart';
import '../domain/pass_activity_date.dart';
import 'movie/movie_ticket_chrome.dart';

/// Layout and formatting shared by the train, bus and flight faces.
///
/// Each face keeps its own metrics and type ramp; these pieces take them as
/// arguments.

// ── Formatting ────────────────────────────────────────────────────────────────

/// Shown in place of a value the ticket does not carry.
const String kPassAbsent = '—';

String orDash(String value) =>
    value.trim().isEmpty ? kPassAbsent : value.trim();

/// "16 Aug 2026" -> "Sun, 16 Aug". The year is noise on a live ticket; the
/// weekday is what people plan around.
String passHeaderDate(String raw) {
  final DateTime? d = PassActivityDate.parse(raw);
  if (d == null) return orDash(raw);
  return '${DateNames.weekdaysShort[d.weekday - 1]}, '
      '${d.day} ${DateNames.monthsShort[d.month - 1]}';
}

/// "Navadeep Naidu" alone; "Navadeep and 1 other" for a group.
///
/// [unnamed] stands in for a group's lead whose name is missing.
String passengerSummary(
  Iterable<String> names, {
  String unnamed = 'Traveller',
}) {
  if (names.isEmpty) return kPassAbsent;
  final String lead = names.first.trim();
  if (names.length == 1) return orDash(lead);
  final String first = lead.isEmpty ? unnamed : lead.split(' ').first;
  final int others = names.length - 1;
  return '$first and $others ${others == 1 ? 'other' : 'others'}';
}

// ── Surface ───────────────────────────────────────────────────────────────────

/// The notched one-colour ticket every face draws on: shadow outside, 1 dp
/// highlight along the top edge, [children] stacked over the surface.
class PassFaceSurface extends StatelessWidget {
  const PassFaceSurface({
    super.key,
    required this.size,
    required this.cornerR,
    required this.notchR,
    required this.notchFromBottom,
    required this.surface,
    required this.edge,
    required this.tear,
    required this.shadowAlpha,
    required this.showShadow,
    required this.children,
  });

  final Size size;
  final double cornerR;
  final double notchR;
  final double notchFromBottom;
  final Color surface;
  final Color edge;

  /// The dots across the tear line.
  final Color tear;
  final double shadowAlpha;
  final bool showShadow;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(cornerR),
        boxShadow: showShadow
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: shadowAlpha),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                  spreadRadius: -4,
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: ClipPath(
        clipper: TicketShapeClipper(
          cornerR: cornerR,
          notchR: notchR,
          notchFromBottom: notchFromBottom,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(child: ColoredBox(color: surface)),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 1,
              child: ColoredBox(color: edge),
            ),
            Positioned(
              left: notchR + 6,
              right: notchR + 6,
              top: size.height - notchFromBottom - 1.5,
              height: 3,
              child: CustomPaint(painter: _TearPainter(tear)),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Round dots on an even pitch, centred so both ends match.
class _TearPainter extends CustomPainter {
  const _TearPainter(this.color);

  final Color color;

  static const double _pitch = 8;
  static const double _radius = 1.1;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = color;
    final int count = (size.width / _pitch).floor();
    final double start = (size.width - (count - 1) * _pitch) / 2;
    for (int i = 0; i < count; i++) {
      canvas.drawCircle(
        Offset(start + i * _pitch, size.height / 2),
        _radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TearPainter old) => old.color != color;
}

// ── Text placement ────────────────────────────────────────────────────────────

/// Positions [child] so its text baseline lands exactly on [baseline].
///
/// Placing by `top` instead would need each font's ascent, which differs
/// between Geist and the fallback face google_fonts uses before the real font
/// arrives — the card would shift on first launch and settle later.
class PassBaselined extends StatelessWidget {
  const PassBaselined({
    super.key,
    required this.baseline,
    required this.child,
    this.left,
    this.right,
    this.width,
  });

  final double baseline;
  final Widget child;
  final double? left;
  final double? right;

  /// Width of the text column, passed to the child as a *tight* constraint.
  final double? width;

  @override
  Widget build(BuildContext context) {
    // RenderBaseline lays its child out under constraints.loosen() and pins it
    // at Offset(0, top). A Text child therefore shrink-wraps and sits flush
    // left no matter what, so `textAlign: TextAlign.right` silently does
    // nothing. The SizedBox restores a tight width so the child fills the
    // column and can align inside it.
    final Widget sized = width == null
        ? child
        : SizedBox(width: width, child: child);

    return Positioned(
      left: left,
      right: right,
      width: width,
      top: 0,
      child: Baseline(
        baseline: baseline,
        baselineType: TextBaseline.alphabetic,
        child: sized,
      ),
    );
  }
}

/// Two texts pinned to opposite ends of one baseline-aligned row, each allowed
/// at most half the width so a long name ellipsizes instead of colliding.
class PassEnds extends StatelessWidget {
  const PassEnds({
    super.key,
    required this.start,
    required this.end,
    required this.gap,
  });

  /// One line of [style] at each end.
  PassEnds.text(
    String start,
    String end, {
    super.key,
    required TextStyle style,
    required this.gap,
  }) : start = Text(
         start,
         maxLines: 1,
         overflow: TextOverflow.ellipsis,
         style: style,
       ),
       end = Text(
         end,
         maxLines: 1,
         overflow: TextOverflow.ellipsis,
         textAlign: TextAlign.right,
         style: style,
       );

  final Widget start;
  final Widget end;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        // Rows, not Align: an Align would expand to the full height Baseline
        // hands down and centre the text in it, losing the baseline.
        Expanded(child: _side(start, MainAxisAlignment.start)),
        SizedBox(width: gap),
        Expanded(child: _side(end, MainAxisAlignment.end)),
      ],
    );
  }

  static Widget _side(Widget child, MainAxisAlignment alignment) => Row(
    mainAxisAlignment: alignment,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: <Widget>[Flexible(child: child)],
  );
}

/// The status sentence: [lead] muted, then [emphasis] in semibold.
class PassStatusLine extends StatelessWidget {
  const PassStatusLine({
    super.key,
    required this.lead,
    required this.emphasis,
    required this.leadStyle,
    required this.emphasisStyle,
  });

  final String lead;
  final String emphasis;
  final TextStyle leadStyle;
  final TextStyle emphasisStyle;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: <TextSpan>[
        if (lead.isNotEmpty) TextSpan(text: '$lead ', style: leadStyle),
        TextSpan(
          text: emphasis,
          style: emphasisStyle.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

// ── Route rule ────────────────────────────────────────────────────────────────

enum _Slot { departure, arrival, rule, duration }

/// The route rule in the gap two big times leave, with the duration centred
/// above it.
///
/// [departure] and [arrival] are laid out invisibly to reserve their widths, so
/// the rule's ends come from layout rather than from a TextPainter measured in
/// build — which would run once, before Geist resolves, and keep the fallback
/// face's widths forever.
class PassRouteRule extends StatelessWidget {
  const PassRouteRule({
    super.key,
    required this.departure,
    required this.arrival,
    required this.progress,
    required this.track,
    required this.fill,
    required this.duration,
    required this.durationStyle,
    required this.ruleGap,
    required this.durationGap,
    this.durationOverhang = 0,
    this.ruleKey,
  });

  final Widget departure;
  final Widget arrival;
  final double progress;
  final Color track;
  final Color fill;
  final String duration;
  final TextStyle durationStyle;

  /// Clear space between a time and the end of the rule.
  final double ruleGap;

  /// Clear space between the duration's line box and the rule.
  final double durationGap;

  /// How much wider than the rule the duration may run.
  final double durationOverhang;
  final Key? ruleKey;

  @override
  Widget build(BuildContext context) {
    return CustomMultiChildLayout(
      delegate: _BetweenTimesDelegate(
        ruleGap: ruleGap,
        durationGap: durationGap,
        durationOverhang: durationOverhang,
      ),
      children: <Widget>[
        LayoutId(
          id: _Slot.departure,
          child: Opacity(opacity: 0, child: departure),
        ),
        LayoutId(
          id: _Slot.arrival,
          child: Opacity(opacity: 0, child: arrival),
        ),
        LayoutId(
          id: _Slot.rule,
          child: CustomPaint(
            key: ruleKey,
            painter: _RoutePainter(
              progress: progress,
              track: track,
              fill: fill,
            ),
          ),
        ),
        if (duration.isNotEmpty)
          LayoutId(
            id: _Slot.duration,
            child: Text(
              duration,
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
              style: durationStyle,
            ),
          ),
      ],
    );
  }
}

/// A delegate rather than a Row because a Row asserts when its children do not
/// fit, and an unparseable time or the test font's full-em glyphs can make the
/// two times wider than the card. Here the rule just collapses to nothing.
class _BetweenTimesDelegate extends MultiChildLayoutDelegate {
  _BetweenTimesDelegate({
    required this.ruleGap,
    required this.durationGap,
    required this.durationOverhang,
  });

  final double ruleGap;
  final double durationGap;
  final double durationOverhang;

  @override
  void performLayout(Size size) {
    final BoxConstraints loose = BoxConstraints(maxWidth: size.width);
    final double dep = layoutChild(_Slot.departure, loose).width;
    final double arr = layoutChild(_Slot.arrival, loose).width;
    positionChild(_Slot.departure, Offset.zero);
    positionChild(_Slot.arrival, Offset.zero);

    final double start = dep + ruleGap;
    final double ruleWidth = math.max(0, size.width - arr - ruleGap - start);
    layoutChild(
      _Slot.rule,
      BoxConstraints.tightFor(width: ruleWidth, height: 1),
    );
    positionChild(_Slot.rule, Offset(start, size.height - 1));

    if (hasChild(_Slot.duration)) {
      final Size d = layoutChild(
        _Slot.duration,
        BoxConstraints(maxWidth: ruleWidth + durationOverhang),
      );
      positionChild(
        _Slot.duration,
        Offset(
          start + (ruleWidth - d.width) / 2,
          size.height - 1 - durationGap - d.height,
        ),
      );
    }
  }

  @override
  bool shouldRelayout(covariant _BetweenTimesDelegate old) =>
      old.ruleGap != ruleGap ||
      old.durationGap != durationGap ||
      old.durationOverhang != durationOverhang;
}

/// The route line: a faint track with the travelled share drawn in ink.
class _RoutePainter extends CustomPainter {
  const _RoutePainter({
    required this.progress,
    required this.track,
    required this.fill,
  });

  final double progress;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final Paint paint = Paint()..strokeWidth = 1;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), paint..color = track);
    if (progress > 0) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width * progress.clamp(0.0, 1.0), y),
        paint..color = fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RoutePainter old) =>
      old.progress != progress || old.track != track || old.fill != fill;
}
