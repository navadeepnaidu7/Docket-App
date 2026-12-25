import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/format/date_names.dart';
import '../domain/pass_activity_date.dart';
import 'movie/movie_ticket_chrome.dart';
import 'pass_face_theme.dart';

/// Layout and formatting shared by the train, bus and flight faces, drawn on
/// [PassFaceMetrics] in [PassFaceType]. Anything a face sets differently is an
/// argument.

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

/// Every seat for a small group; past three, the first and a count — a cut-off
/// list reads as broken.
String seatSummary(List<String> seats) {
  if (seats.isEmpty) return kPassAbsent;
  if (seats.length <= 3) return seats.join(', ');
  return '${seats.first} and ${seats.length - 1} more';
}

// ── Surface ───────────────────────────────────────────────────────────────────

/// The notched one-colour ticket every face draws on: shadow outside, 1 dp
/// highlight along the top edge, [children] stacked over the surface.
class PassFaceSurface extends StatelessWidget {
  const PassFaceSurface({
    super.key,
    required this.surface,
    required this.edge,
    required this.tear,
    required this.shadowAlpha,
    required this.showShadow,
    required this.children,
  });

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
      width: PassFaceMetrics.width,
      height: PassFaceMetrics.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(PassFaceMetrics.cornerR),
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
        clipper: const TicketShapeClipper(
          cornerR: PassFaceMetrics.cornerR,
          notchR: PassFaceMetrics.notchR,
          notchFromBottom: PassFaceMetrics.notchFromBottom,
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
              left: PassFaceMetrics.notchR + 6,
              right: PassFaceMetrics.notchR + 6,
              top: PassFaceMetrics.tearY - 1.5,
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

  /// [text] in [style], cut with an ellipsis where it outgrows [width].
  PassBaselined.text(
    String text, {
    super.key,
    required this.baseline,
    required TextStyle style,
    this.left,
    this.right,
    this.width,
    int maxLines = 1,
    TextAlign? align,
  }) : child = Text(
         text,
         maxLines: maxLines,
         overflow: TextOverflow.ellipsis,
         textAlign: align,
         style: style,
       );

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
  const PassEnds({super.key, required this.start, required this.end});

  /// One line of [style] at each end.
  PassEnds.text(String start, String end, {super.key, required TextStyle style})
    : start = Text(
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

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        // Rows, not Align: an Align would expand to the full height Baseline
        // hands down and centre the text in it, losing the baseline.
        Expanded(child: _side(start, MainAxisAlignment.start)),
        const SizedBox(width: PassFaceMetrics.columnGap),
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

// ── Shared rows ───────────────────────────────────────────────────────────────

/// The top row: [name] at the left, [date] on its baseline at the right.
class PassHeaderRow extends StatelessWidget {
  const PassHeaderRow({
    super.key,
    required this.name,
    required this.date,
    required this.ink,
  });

  final Widget name;
  final String date;
  final Color ink;

  @override
  Widget build(BuildContext context) => PassBaselined(
    baseline: PassFaceMetrics.nameBaseline,
    left: PassFaceMetrics.inset,
    width: PassFaceMetrics.contentWidth,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Expanded(child: name),
        const SizedBox(width: 16),
        Text(date, maxLines: 1, style: PassFaceType.date(ink)),
      ],
    ),
  );
}

/// "+1" in the right margin, for an arrival [days] after the departure.
class PassDayMarker extends StatelessWidget {
  const PassDayMarker(
    this.days, {
    super.key,
    required this.style,
    this.baseline = PassFaceMetrics.dayMarkerBaseline,
    this.gap = 4,
  });

  final int days;
  final TextStyle style;
  final double baseline;

  /// Clear space between the content edge and the marker.
  final double gap;

  @override
  Widget build(BuildContext context) => PassBaselined(
    baseline: baseline,
    left: PassFaceMetrics.contentRight + gap,
    child: Text('+$days', maxLines: 1, softWrap: false, style: style),
  );
}

/// The status sentence — [lead] in [muted], then [emphasis] in semibold — with
/// [detail] on a quieter line under it.
List<Widget> passStatusBlock({
  required String lead,
  required String emphasis,
  required Color muted,
  required Color emphasisColor,
  List<TextSpan> detail = const <TextSpan>[],
  double leadBaseline = PassFaceMetrics.leadBaseline,
  double detailBaseline = PassFaceMetrics.detailBaseline,
}) {
  Widget line(double baseline, List<TextSpan> spans) => PassBaselined(
    baseline: baseline,
    left: PassFaceMetrics.inset,
    width: PassFaceMetrics.contentWidth,
    child: Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );

  return <Widget>[
    line(
      // A lone lead line drops to the middle of the two-line block, so a card
      // with nothing more to say keeps even space to the tear.
      detail.isEmpty ? (leadBaseline + detailBaseline) / 2 : leadBaseline,
      <TextSpan>[
        if (lead.isNotEmpty)
          TextSpan(text: '$lead ', style: PassFaceType.lead(muted)),
        TextSpan(
          text: emphasis,
          style: PassFaceType.lead(
            emphasisColor,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    ),
    if (detail.isNotEmpty) line(detailBaseline, detail),
  ];
}

// ── Route rule ────────────────────────────────────────────────────────────────

enum _Slot { departure, arrival, rule, duration }

/// The route rule in the gap the train's and bus's two big times leave, with
/// the duration centred above it.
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
    required this.durationColor,
    required this.ruleGap,
    this.durationOverhang = 0,
    this.ruleKey,
  });

  final Widget departure;
  final Widget arrival;
  final double progress;
  final Color track;
  final Color fill;
  final String duration;
  final Color durationColor;

  /// Clear space between a time and the end of the rule.
  final double ruleGap;

  /// How much wider than the rule the duration may run.
  final double durationOverhang;
  final Key? ruleKey;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: PassFaceMetrics.inset,
      right: PassFaceMetrics.inset,
      top: PassFaceMetrics.ruleY - 0.5 - PassFaceMetrics.ruleLift,
      height: PassFaceMetrics.ruleLift + 1,
      child: CustomMultiChildLayout(
        delegate: _BetweenTimesDelegate(
          ruleGap: ruleGap,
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
                style: PassFaceType.duration(durationColor),
              ),
            ),
        ],
      ),
    );
  }
}

/// A delegate rather than a Row because a Row asserts when its children do not
/// fit, and an unparseable time or the test font's full-em glyphs can make the
/// two times wider than the card. Here the rule just collapses to nothing.
class _BetweenTimesDelegate extends MultiChildLayoutDelegate {
  _BetweenTimesDelegate({
    required this.ruleGap,
    required this.durationOverhang,
  });

  final double ruleGap;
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
          size.height - 1 - PassFaceMetrics.durationGap - d.height,
        ),
      );
    }
  }

  @override
  bool shouldRelayout(covariant _BetweenTimesDelegate old) =>
      old.ruleGap != ruleGap || old.durationOverhang != durationOverhang;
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
