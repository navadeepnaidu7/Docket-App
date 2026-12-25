import 'package:flutter/material.dart';

import '../../domain/bus_pass_models.dart';
import '../pass_face_layout.dart';
import '../pass_face_theme.dart';
import 'bus_brand_style.dart';
import 'bus_coach_painter.dart';
import 'bus_journey_status.dart';
import 'bus_pass_theme.dart';

export 'bus_journey_status.dart' show busArrivalDayOffset, busDurationLabel;

/// Bus pass face — the train pass's layout on one solid operator surface, with
/// a tone-on-tone coach pulling out of the stub's corner.
///
/// Laid out against a fixed canvas and scaled by `WalletCardCanvas`. Every line
/// is placed by baseline. The face never draws a code; the detail screen shows
/// it under the card. Spec in `docs/features/bus-pass-redesign.md`.
class BusTicketFace extends StatelessWidget {
  const BusTicketFace({
    super.key,
    required this.pass,
    this.useBrandColors = false,
    this.showShadow = true,
    this.clock = DateTime.now,
  });

  final BusPass pass;

  /// Force the live palette on a pass the wallet considers expired.
  final bool useBrandColors;

  final bool showShadow;

  /// Injected for tests so the status sentence is deterministic.
  final DateTime Function() clock;

  @visibleForTesting
  static const Key departureKey = Key('bus_pass.departure');
  @visibleForTesting
  static const Key arrivalKey = Key('bus_pass.arrival');
  @visibleForTesting
  static const Key coachKey = Key('bus_pass.coach');

  @override
  Widget build(BuildContext context) {
    final BusPass p = pass;
    final BusBrandStyle c = BusBrandStyle.forPass(
      p,
      useBrandColors: useBrandColors,
    );
    final BusJourneyStatus status = resolveBusJourneyStatus(p, clock());

    final ({String time, String meridiem})? dep = busClock12(p.departTime);
    final ({String time, String meridiem})? arr = busClock12(p.arriveTime);
    final int dayOffset = busArrivalDayOffset(p);
    final String duration = busDurationLabel(p);
    final String booking = p.bookingId.trim();
    final String fare = p.fare.trim();
    final String seat = _seatLabel(p);

    const double inset = PassFaceMetrics.inset;
    const double half = PassFaceMetrics.halfWidth;

    final String fromCity = orDash(p.resolvedFromCity);
    final String toCity = orDash(p.resolvedToCity);
    final String fromStop = _stopUnder(
      _stationOf(p.boardingLocation, p.boardingPoint),
      fromCity,
    );
    final String toStop = _stopUnder(_stationOf(p.dropLocation, ''), toCity);

    return PassFaceSurface(
      surface: c.surface,
      edge: c.edge,
      tear: c.faint,
      shadowAlpha: c.shadowAlpha,
      showShadow: showShadow,
      children: <Widget>[
        // Under everything else, so a long value passes over it rather
        // than behind it.
        Positioned(
          left: BusPassMetrics.coachLeft,
          top: BusPassMetrics.coachTop,
          width: BusPassMetrics.coachWidth,
          height: BusPassMetrics.coachHeight,
          child: ExcludeSemantics(
            child: CustomPaint(
              key: BusTicketFace.coachKey,
              painter: BusCoachPainter(
                body: c.coachBody,
                shade: c.coachShade,
                surface: c.surface,
              ),
            ),
          ),
        ),

        // ── Header ──
        PassHeaderRow(
          name: _Wordmark(pass: p, style: c),
          date: passHeaderDate(p.date),
          ink: c.ink,
        ),
        if (booking.isNotEmpty)
          PassBaselined.text(
            'Booking $booking',
            baseline: PassFaceMetrics.referenceBaseline,
            left: inset,
            width: PassFaceMetrics.contentWidth,
            style: PassFaceType.small(c.muted),
          ),

        // ── Journey ──
        PassBaselined(
          baseline: PassFaceMetrics.cityBaseline,
          left: inset,
          width: PassFaceMetrics.contentWidth,
          child: PassEnds.text(
            fromCity,
            toCity,
            style: PassFaceType.small(c.muted),
          ),
        ),
        PassRouteRule(
          departure: _Time(dep, c),
          arrival: _Time(arr, c),
          progress: status.progress,
          track: c.faint,
          fill: c.ink,
          duration: duration,
          durationColor: c.muted,
          ruleGap: BusPassMetrics.ruleGap,
          // The duration may use the clear space either side of the rule
          // too; a long overnight run on a short rule still prints whole.
          durationOverhang: 2 * BusPassMetrics.ruleGap - 4,
        ),
        PassBaselined(
          baseline: PassFaceMetrics.timeBaseline,
          left: inset - (dep == null ? 0 : PassTimeOptics.leftPull(dep.time)),
          child: _Time(dep, c, key: BusTicketFace.departureKey),
        ),
        // The meridiem ends the row, so the arrival needs no bearing
        // correction: 14 dp capitals sit on the edge like the text above.
        PassBaselined(
          baseline: PassFaceMetrics.timeBaseline,
          right: inset,
          child: _Time(arr, c, key: BusTicketFace.arrivalKey),
        ),
        if (dayOffset > 0)
          PassDayMarker(dayOffset, style: PassFaceType.dayMarker(c.muted)),
        if (fromStop.isNotEmpty)
          PassBaselined.text(
            fromStop,
            baseline: PassFaceMetrics.stopBaseline,
            left: inset,
            width: half,
            maxLines: 2,
            style: BusPassType.stop(c.muted),
          ),
        if (toStop.isNotEmpty)
          PassBaselined.text(
            toStop,
            baseline: PassFaceMetrics.stopBaseline,
            right: inset,
            width: half,
            maxLines: 2,
            align: TextAlign.right,
            style: BusPassType.stop(c.muted),
          ),

        // ── Status ──
        ...passStatusBlock(
          lead: status.lead,
          emphasis: status.emphasis,
          muted: c.muted,
          emphasisColor: c.ink,
          detail: <TextSpan>[
            if (status.detail.isNotEmpty)
              TextSpan(
                text: status.detail,
                style: PassFaceType.detail(c.muted),
              ),
          ],
        ),

        // ── Stub ──
        PassBaselined.text(
          'Seat',
          baseline: PassFaceMetrics.stubLabelBaseline,
          left: inset,
          style: PassFaceType.label(c.muted),
        ),
        PassBaselined.text(
          seat,
          baseline: BusPassMetrics.seatBaseline,
          left: inset,
          width: BusPassMetrics.seatWidth,
          style: BusPassType.seat(
            c.ink,
            long: seat.length > BusPassType.seatShortLength,
          ),
        ),
        if (fare.isNotEmpty) ...<Widget>[
          PassBaselined.text(
            'Fare',
            baseline: PassFaceMetrics.stubLabelBaseline,
            right: inset,
            style: PassFaceType.label(c.muted),
          ),
          PassBaselined.text(
            fare,
            baseline: BusPassMetrics.seatBaseline,
            right: inset,
            style: PassFaceType.value(c.ink),
          ),
        ],
        PassBaselined.text(
          'Passengers',
          baseline: BusPassMetrics.passengerLabelBaseline,
          left: inset,
          style: PassFaceType.label(c.muted),
        ),
        PassBaselined.text(
          passengerSummary(p.passengers.map((BusPassenger x) => x.name)),
          baseline: BusPassMetrics.passengerBaseline,
          left: inset,
          width: BusPassMetrics.passengerWidth,
          style: PassFaceType.value(c.ink),
        ),
      ],
    );
  }
}

// ── Pieces ────────────────────────────────────────────────────────────────────

class _Wordmark extends StatelessWidget {
  const _Wordmark({required this.pass, required this.style});

  final BusPass pass;
  final BusBrandStyle style;

  @override
  Widget build(BuildContext context) {
    if (!style.hasWordmark) {
      return Text(
        orDash(pass.operator.trim()),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: PassFaceType.name(style.ink),
      );
    }
    // Two runs on one baseline, so "redBus" keeps its light-then-bold lockup.
    return Text.rich(
      TextSpan(
        children: <TextSpan>[
          TextSpan(
            text: style.wordmarkLead,
            style: BusPassType.nameLight(style.ink),
          ),
          TextSpan(
            text: style.wordmarkTail,
            style: PassFaceType.name(style.ink),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// A big time with its meridiem on the same baseline, or a dash when the
/// ticket's time does not parse — free text at 44 dp would run off the card.
class _Time extends StatelessWidget {
  const _Time(this.clock, this.style, {super.key});

  final ({String time, String meridiem})? clock;
  final BusBrandStyle style;

  @override
  Widget build(BuildContext context) {
    final ({String time, String meridiem})? t = clock;
    if (t == null) {
      return Text(
        kPassAbsent,
        maxLines: 1,
        style: PassFaceType.time(style.ink),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Text(
          t.time,
          maxLines: 1,
          softWrap: false,
          style: PassFaceType.time(style.ink),
        ),
        const SizedBox(width: BusPassMetrics.meridiemGap),
        Text(
          t.meridiem,
          maxLines: 1,
          softWrap: false,
          style: BusPassType.meridiem(style.muted),
        ),
      ],
    );
  }
}

// ── Formatting ────────────────────────────────────────────────────────────────

/// The station part of a free-text stop.
///
/// Operators write the stop as "city, station" ("Bengaluru, Kempegowda Bus
/// Station"); the city already sits above the time, so the station is what
/// goes under it. An explicit boarding point from the payload wins outright.
String _stationOf(String location, String explicitPoint) {
  final String point = explicitPoint.trim();
  if (point.isNotEmpty) return point;

  final String value = location.trim();
  final int i = value.indexOf(',');
  if (i < 0) return value;

  final String tail = value.substring(i + 1).trim();
  return tail.isEmpty ? value : tail;
}

/// [station], unless it only repeats [city] — printing the same word above
/// and below a time looks like a bug.
String _stopUnder(String station, String city) =>
    station.toLowerCase() == city.toLowerCase() ? '' : station;

String _seatLabel(BusPass pass) {
  final String explicit = pass.seatDetails.trim();
  return seatSummary(<String>[
    for (final String s
        in explicit.isNotEmpty
            ? explicit.split(',')
            : pass.passengers.map((BusPassenger p) => p.seat))
      if (s.trim().isNotEmpty) s.trim(),
  ]);
}
