import 'package:flutter/material.dart';

import '../../domain/ticket_models.dart';
import '../pass_face_layout.dart';
import 'train_journey_status.dart';
import 'train_pass_theme.dart';

/// How dense the shared train face should render.
///
/// Both densities draw the *same* face on the same [TrainPassMetrics.canvas];
/// the enum survives so call sites keep saying which context they are in.
enum TrainTicketDensity {
  /// Passes stack — the card in the wallet carousel.
  glance,

  /// Fullscreen detail — identical layout, scaled up.
  detail,
}

/// Train pass face — one graphite surface, type and spacing only.
///
/// Laid out against a fixed canvas and scaled by `WalletCardCanvas`. Every line
/// is placed by baseline; see `docs/features/train-pass-redesign.md`.
class TrainTicketFace extends StatelessWidget {
  const TrainTicketFace({
    super.key,
    required this.ticket,
    required this.density,
    this.useBrandColors = false,
    this.widthFactor,
    this.showShadow = true,
    this.clock = DateTime.now,
  });

  final MockTicket ticket;
  final TrainTicketDensity density;

  /// Force the live palette on a pass the wallet considers expired.
  final bool useBrandColors;

  /// Retained for callers that inset the face inside its box.
  final double? widthFactor;

  final bool showShadow;

  /// Injected for tests so the status sentence is deterministic.
  final DateTime Function() clock;

  @visibleForTesting
  static const Key departureKey = Key('train_pass.departure');
  @visibleForTesting
  static const Key arrivalKey = Key('train_pass.arrival');
  @visibleForTesting
  static const Key routeKey = Key('train_pass.route');

  @override
  Widget build(BuildContext context) {
    final MockTicket t = ticket;
    final bool isExpired = !useBrandColors && t.status == TicketStatus.expired;
    final TrainPassColors c = TrainPassColors.of(isExpired: isExpired);
    final TrainJourneyStatus status = resolveTrainJourneyStatus(t, clock());

    final int? depShift = status.departureShiftMinutes;
    final int? arrShift = status.arrivalShiftMinutes;
    final String dep = _faceTime(t.departTime, depShift);
    final String arr = _faceTime(t.arriveTime, arrShift);
    final int dayOffset = trainArrivalDayOffset(t);

    const double inset = TrainPassMetrics.inset;
    const double width = TrainPassMetrics.contentWidth;

    final Widget card = PassFaceSurface(
      size: TrainPassMetrics.canvas,
      cornerR: TrainPassMetrics.cornerR,
      notchR: TrainPassMetrics.notchR,
      notchFromBottom: TrainPassMetrics.notchFromBottom,
      surface: c.surface,
      edge: c.edge,
      tear: c.faint,
      shadowAlpha: c.shadowAlpha,
      showShadow: showShadow,
      children: <Widget>[
        // ── Header ──
        PassBaselined(
          baseline: TrainPassMetrics.nameBaseline,
          left: inset,
          width: width,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Text(
                  t.trainName.trim().isEmpty
                      ? 'Train ticket'
                      : t.trainName.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TrainPassType.name(c.ink),
                ),
              ),
              const SizedBox(width: 16),
              Text(
                passHeaderDate(t.date),
                maxLines: 1,
                style: TrainPassType.date(c.ink),
              ),
            ],
          ),
        ),
        PassBaselined(
          baseline: TrainPassMetrics.numberBaseline,
          left: inset,
          width: width,
          child: Text(
            orDash(t.trainNumber),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TrainPassType.small(c.muted),
          ),
        ),

        // ── Journey ──
        PassBaselined(
          baseline: TrainPassMetrics.cityBaseline,
          left: inset,
          width: width,
          child: PassEnds.text(
            orDash(t.fromName),
            orDash(t.toName),
            style: TrainPassType.small(c.muted),
            gap: _endsGap,
          ),
        ),

        Positioned(
          left: inset,
          right: inset,
          top: TrainPassMetrics.ruleY - 0.5 - TrainPassMetrics.ruleLift,
          height: TrainPassMetrics.ruleLift + 1,
          child: PassRouteRule(
            departure: _bigTime(dep, c.ink),
            arrival: _bigTime(arr, c.ink),
            progress: status.progress,
            track: c.faint,
            fill: c.ink,
            duration: t.duration.trim(),
            durationStyle: TrainPassType.duration(c.muted),
            ruleGap: TrainPassMetrics.ruleGap,
            durationGap: TrainPassMetrics.durationGap,
            ruleKey: TrainTicketFace.routeKey,
          ),
        ),
        PassBaselined(
          baseline: TrainPassMetrics.timeBaseline,
          left: inset - TrainTimeOptics.leftPull(dep),
          child: _bigTime(
            dep,
            depShift != null ? c.warning : c.ink,
            key: TrainTicketFace.departureKey,
          ),
        ),
        PassBaselined(
          baseline: TrainPassMetrics.timeBaseline,
          right: inset - TrainTimeOptics.rightPush(arr),
          child: _bigTime(
            arr,
            arrShift != null ? c.warning : c.ink,
            key: TrainTicketFace.arrivalKey,
          ),
        ),
        if (dayOffset > 0)
          PassBaselined(
            baseline: TrainPassMetrics.dayMarkerBaseline,
            left: TrainPassMetrics.contentRight + TrainPassMetrics.dayMarkerGap,
            child: Text(
              '+$dayOffset',
              maxLines: 1,
              softWrap: false,
              style: TrainPassType.dayMarker(c.muted),
            ),
          ),
        PassBaselined(
          baseline: TrainPassMetrics.codeBaseline,
          left: inset,
          width: width,
          child: PassEnds(
            gap: _endsGap,
            start: _CodeWithWas(
              code: _code(t.fromCode),
              was: depShift == null ? null : trainClock24(t.departTime),
              colors: c,
            ),
            end: _CodeWithWas(
              code: _code(t.toCode),
              was: arrShift == null ? null : trainClock24(t.arriveTime),
              colors: c,
              trailing: true,
            ),
          ),
        ),

        // ── Status ──
        PassBaselined(
          // A lone lead line drops to the middle of the two-line block, so
          // a card with nothing more to say keeps even space to the tear.
          baseline: status.details.isEmpty
              ? (TrainPassMetrics.leadBaseline +
                        TrainPassMetrics.detailBaseline) /
                    2
              : TrainPassMetrics.leadBaseline,
          left: inset,
          width: width,
          child: PassStatusLine(
            lead: status.lead,
            emphasis: status.emphasis,
            leadStyle: TrainPassType.lead(c.muted),
            emphasisStyle: TrainPassType.lead(
              _tone(status.emphasisTone, c, c.ink),
            ),
          ),
        ),
        if (status.details.isNotEmpty)
          PassBaselined(
            baseline: TrainPassMetrics.detailBaseline,
            left: inset,
            width: width,
            child: Text.rich(
              TextSpan(children: _detailSpans(status, c)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),

        // ── Stub ──
        ..._field('Coach', _coaches(t), 0, c, left: inset),
        ..._field(
          'Berth',
          _berths(t),
          0,
          c,
          left: TrainPassMetrics.columnTwoX,
          width: TrainPassMetrics.berthWidth,
        ),
        ..._field('Class', _classCode(t.ticketClass), 0, c, end: true),
        ..._field(
          'Passengers',
          // A nameless lead prints as nothing here, unlike the bus face.
          passengerSummary(
            t.passengers.map((TicketPassenger x) => x.name),
            unnamed: '',
          ),
          1,
          c,
          left: inset,
          width: TrainPassMetrics.columnWidth * 2,
        ),
        ..._field('Platform', _platform(t.platformLabel), 1, c, end: true),
      ],
    );

    final double factor = widthFactor ?? 1.0;
    if (factor >= 0.999) return card;
    return Align(
      child: FractionallySizedBox(widthFactor: factor, child: card),
    );
  }

  /// Clear space between the two halves of a split row.
  static const double _endsGap = 16;

  static Widget _bigTime(String time, Color color, {Key? key}) => Text(
    time,
    key: key,
    maxLines: 1,
    softWrap: false,
    style: TrainPassType.time(color),
  );

  List<Widget> _field(
    String label,
    String value,
    int row,
    TrainPassColors c, {
    double? left,
    double width = TrainPassMetrics.columnWidth,
    bool end = false,
  }) {
    final TextAlign align = end ? TextAlign.right : TextAlign.left;
    final double? right = end ? TrainPassMetrics.inset : null;
    return <Widget>[
      PassBaselined(
        baseline: TrainPassMetrics.labelBaseline(row),
        left: left,
        right: right,
        width: width,
        child: Text(
          label,
          maxLines: 1,
          textAlign: align,
          style: TrainPassType.label(c.muted),
        ),
      ),
      PassBaselined(
        baseline: TrainPassMetrics.valueBaseline(row),
        left: left,
        right: right,
        width: width,
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: TrainPassType.value(c.ink),
        ),
      ),
    ];
  }

  static List<TextSpan> _detailSpans(
    TrainJourneyStatus status,
    TrainPassColors c,
  ) {
    final List<TextSpan> out = <TextSpan>[];
    for (int i = 0; i < status.details.length; i++) {
      final TrainStatusPart part = status.details[i];
      final String text = i == 0
          ? part.text[0].toUpperCase() + part.text.substring(1)
          : part.text;
      if (i > 0) {
        out.add(TextSpan(text: ', ', style: TrainPassType.detail(c.muted)));
      }
      out.add(
        TextSpan(
          text: text,
          style: TrainPassType.detail(_tone(part.tone, c, c.muted)),
        ),
      );
    }
    return out;
  }

  static Color _tone(TrainStatusTone tone, TrainPassColors c, Color neutral) =>
      switch (tone) {
        TrainStatusTone.neutral => neutral,
        TrainStatusTone.warning => c.warning,
        TrainStatusTone.critical => c.critical,
      };
}

// ── Formatting ────────────────────────────────────────────────────────────────

String _code(String raw) => orDash(raw.trim().toUpperCase());

/// A parseable time in 24-hour form, else a dash. Free text ("To be
/// announced") set at 50 dp would run straight off the card.
String _faceTime(String raw, int? shiftMinutes) => parseTrainClock(raw) == null
    ? kPassAbsent
    : trainClock24(raw, shiftMinutes: shiftMinutes ?? 0);

String _coaches(MockTicket t) {
  if (t.passengers.isEmpty) return kPassAbsent;
  final List<String> coaches = <String>{
    for (final TicketPassenger p in t.passengers)
      if (p.coach.trim().isNotEmpty) p.coach.trim(),
  }.toList();
  return coaches.isEmpty ? kPassAbsent : coaches.join(', ');
}

/// "32 Lower" for one traveller; seat numbers alone for a small group, and the
/// first seat plus a count past three — a cut-off list reads as broken.
String _berths(MockTicket t) {
  if (t.passengers.isEmpty) return kPassAbsent;
  if (t.passengers.length == 1) {
    final TicketPassenger p = t.passengers.first;
    return orDash(
      <String>[
        p.seat.trim(),
        p.berth.trim(),
      ].where((String s) => s.isNotEmpty && s != kPassAbsent).join(' '),
    );
  }
  final List<String> seats = <String>[
    for (final TicketPassenger p in t.passengers)
      if (p.seat.trim().isNotEmpty) p.seat.trim(),
  ];
  if (seats.isEmpty) return kPassAbsent;
  if (seats.length <= 3) return seats.join(', ');
  return '${seats.first} and ${seats.length - 1} more';
}

/// The code printed on the ticket and the coach — "AC 3 Tier" -> "3A".
String _classCode(String raw) {
  final String v = raw.trim();
  if (v.isEmpty) return kPassAbsent;
  final String s = v.toLowerCase();
  if (v.length <= 3) return v.toUpperCase();
  if (s.contains('economy')) return '3E';
  if (s.contains('first') || s.contains('ac 1') || s.contains('1 tier')) {
    return '1A';
  }
  if (s.contains('ac 2') || s.contains('2 tier') || s.contains('two tier')) {
    return '2A';
  }
  if (s.contains('ac 3') || s.contains('3 tier') || s.contains('three tier')) {
    return '3A';
  }
  if (s.contains('executive')) return 'EC';
  if (s.contains('chair')) return 'CC';
  if (s.contains('sleeper')) return 'SL';
  if (s.contains('second sitting')) return '2S';
  return v;
}

/// "PF 3" / "Platform 3" / "3" -> "3".
String _platform(String? raw) {
  if (raw == null) return kPassAbsent;
  final String v = raw
      .trim()
      .replaceFirst(RegExp(r'^(platform|pf)[\s.:-]*', caseSensitive: false), '')
      .trim();
  return orDash(v);
}

/// A station code, with the scheduled time struck through beside it when a
/// known delay has moved the time printed above.
class _CodeWithWas extends StatelessWidget {
  const _CodeWithWas({
    required this.code,
    required this.was,
    required this.colors,
    this.trailing = false,
  });

  final String code;
  final String? was;
  final TrainPassColors colors;

  /// The struck time goes before the code on the right-hand side, so the code
  /// itself keeps the shared right edge.
  final bool trailing;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = TrainPassType.small(colors.muted);
    final Widget codeText = Text(code, maxLines: 1, style: style);
    if (was == null || was!.isEmpty) return codeText;
    final Widget wasText = Text(
      was!,
      maxLines: 1,
      style: style.copyWith(
        decoration: TextDecoration.lineThrough,
        decorationColor: colors.muted,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: trailing
          ? <Widget>[wasText, const SizedBox(width: 8), codeText]
          : <Widget>[codeText, const SizedBox(width: 8), wasText],
    );
  }
}
