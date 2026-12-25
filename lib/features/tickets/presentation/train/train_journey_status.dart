import 'package:flutter/foundation.dart';

import '../../domain/pass_activity_date.dart';
import '../../domain/ticket_models.dart';
import '../../domain/train_booking_state.dart';
import '../journey_clock.dart';

/// How loud one piece of the status sentence is.
enum TrainStatusTone { neutral, warning, critical }

/// One comma-joined phrase in the detail line, e.g. "on time".
@immutable
class TrainStatusPart {
  const TrainStatusPart(this.text, [this.tone = TrainStatusTone.neutral]);

  final String text;
  final TrainStatusTone tone;

  @override
  bool operator ==(Object other) =>
      other is TrainStatusPart && other.text == text && other.tone == tone;

  @override
  int get hashCode => Object.hash(text, tone);

  @override
  String toString() => 'TrainStatusPart("$text", ${tone.name})';
}

/// Everything the face says about where a journey stands right now.
///
/// The lead line reads as one sentence in two weights — [lead] muted, then
/// [emphasis] in ink — the same voice as the account summary. [details] is the
/// quieter line under it.
@immutable
class TrainJourneyStatus {
  const TrainJourneyStatus({
    required this.lead,
    required this.emphasis,
    this.emphasisTone = TrainStatusTone.neutral,
    this.details = const <TrainStatusPart>[],
    this.progress = 0,
    this.departureShiftMinutes,
    this.arrivalShiftMinutes,
  });

  /// Muted opening words; empty when [emphasis] stands alone.
  final String lead;
  final String emphasis;
  final TrainStatusTone emphasisTone;
  final List<TrainStatusPart> details;

  /// How much of the route line is filled, 0..1.
  final double progress;

  /// Set when the departure the face shows should move by a known delay.
  final int? departureShiftMinutes;

  /// Set when the arrival the face shows should move by a known delay.
  final int? arrivalShiftMinutes;

  /// [details] as the sentence the face prints, first letter raised.
  String get detailText {
    if (details.isEmpty) return '';
    final String joined = details.map((TrainStatusPart p) => p.text).join(', ');
    return joined[0].toUpperCase() + joined.substring(1);
  }
}

/// Where [pass] stands at [now].
///
/// Pure on purpose: the face reads the clock through an injected callback, so
/// every branch here is unit-testable without pumping a widget.
TrainJourneyStatus resolveTrainJourneyStatus(TrainPass pass, DateTime now) {
  if (pass.isAwaitingJourney) {
    return const TrainJourneyStatus(lead: '', emphasis: 'Fetching journey');
  }

  // A cancelled train makes every other line misleading.
  if (pass.runState == TrainRunState.cancelled) {
    return const TrainJourneyStatus(
      lead: '',
      emphasis: 'Cancelled',
      emphasisTone: TrainStatusTone.critical,
    );
  }

  if (pass.runState == TrainRunState.arrived ||
      pass.status == TicketStatus.expired) {
    final String arrival = trainClock24(pass.arriveTime);
    return TrainJourneyStatus(
      lead: arrival.isEmpty ? '' : 'Arrived',
      emphasis: arrival.isEmpty ? 'Arrived' : arrival,
      details: const <TrainStatusPart>[TrainStatusPart('journey complete')],
      progress: 1,
    );
  }

  final DateTime? departure = trainDepartureAt(pass);
  final DateTime? arrival = trainArrivalAt(pass);
  final int delay = pass.isDelayed ? pass.delayMinutes! : 0;
  final DateTime? expectedDeparture = departure?.add(Duration(minutes: delay));

  final bool originLeft =
      pass.halts.isNotEmpty && pass.halts.first.state == HaltState.departed;
  // A halt flagged "departed" is only believed when the clock agrees: a stale
  // or mis-dated feed must not put "Arrives in 72h" on a train that has not
  // left yet.
  final bool underway =
      (originLeft &&
          (expectedDeparture == null ||
              !now.isBefore(expectedDeparture.subtract(_haltSlack)))) ||
      (expectedDeparture != null &&
          !now.isBefore(expectedDeparture.add(kBoardingGrace)));

  if (underway) {
    final DateTime? expectedArrival = arrival?.add(Duration(minutes: delay));
    final TicketHalt? next = pass.nextHalt;
    final String nextTime = next == null
        ? ''
        : trainClock24(
            (next.actual ?? '').trim().isEmpty ? next.time : next.actual!,
          );
    final List<TrainStatusPart> details = <TrainStatusPart>[
      if (delay > 0)
        TrainStatusPart(
          'running ${formatJourneyMinutes(delay)} late',
          TrainStatusTone.warning,
        ),
      if (next != null && next.station.trim().isNotEmpty)
        TrainStatusPart(
          nextTime.isEmpty
              ? 'next stop ${next.station.trim()}'
              : 'next stop ${next.station.trim()} at $nextTime',
        ),
    ];

    final StatusLine line = expectedArrival == null
        ? (lead: '', emphasis: 'On the way')
        : arrivalCountdown(expectedArrival.difference(now));

    return TrainJourneyStatus(
      lead: line.lead,
      emphasis: line.emphasis,
      details: details,
      progress: pass.progressFraction > 0
          ? pass.progressFraction.clamp(0.0, 1.0).toDouble()
          : journeyProgress(expectedDeparture, expectedArrival, now),
      arrivalShiftMinutes: delay > 0 ? delay : null,
    );
  }

  final List<TrainStatusPart> details = <TrainStatusPart>[
    if (delay > 0)
      TrainStatusPart(
        'running ${formatJourneyMinutes(delay)} late',
        TrainStatusTone.warning,
      )
    // Only claim "on time" when the backend actually said so. Inferring it
    // from the absence of a delay would print a confident status on every
    // pass the server has never reported on.
    else if (pass.runState == TrainRunState.onTime)
      const TrainStatusPart('on time'),
    if (_unconfirmed(pass.bookingStatus))
      TrainStatusPart(
        _orRaw(trainQueueLabel(pass.bookingStatus), pass.bookingStatus.trim()),
        TrainStatusTone.warning,
      ),
    if (_chartPrepared(pass.chartStatus))
      const TrainStatusPart('chart prepared'),
  ];

  final StatusLine line = expectedDeparture == null
      ? (lead: 'Departs at', emphasis: _orDash(trainClock24(pass.departTime)))
      : groundCountdown(expectedDeparture, now);

  return TrainJourneyStatus(
    lead: line.lead,
    emphasis: line.emphasis,
    details: details,
    departureShiftMinutes: delay > 0 ? delay : null,
  );
}

/// Best-effort departure instant: the ISO field when present, otherwise the
/// display date with the display time folded in.
DateTime? trainDepartureAt(TrainPass pass) =>
    journeyInstant(pass.departAt, pass.date, pass.departTime);

/// Best-effort arrival instant, built the same way as [trainDepartureAt].
DateTime? trainArrivalAt(TrainPass pass) => journeyInstant(
  pass.arriveAt,
  pass.arrivalDate.trim().isEmpty ? pass.date : pass.arrivalDate,
  pass.arriveTime,
);

/// Calendar days between departure and arrival, or 0 when unknown.
int trainArrivalDayOffset(TrainPass pass) => arrivalDayOffset(
  PassActivityDate.parse(pass.date),
  PassActivityDate.parse(pass.arrivalDate),
);

/// "07:10 AM" -> "07:10", "02:40 PM" -> "14:40", shifted by [shiftMinutes].
///
/// Railway timetables in India are 24-hour; a meridiem suffix on a 50 dp time
/// would also crowd the route line out. Unparseable input is returned trimmed.
String trainClock24(String raw, {int shiftMinutes = 0}) {
  final ({int hour, int minute})? clock = parseDisplayClock(raw);
  if (clock == null) return raw.trim();
  final int total =
      ((clock.hour * 60 + clock.minute + shiftMinutes) % minutesPerDay +
          minutesPerDay) %
      minutesPerDay;
  final String h = (total ~/ 60).toString().padLeft(2, '0');
  final String m = (total % 60).toString().padLeft(2, '0');
  return '$h:$m';
}

/// How early a "departed" origin halt is trusted, for trains leaving ahead of
/// the timetable.
const Duration _haltSlack = Duration(hours: 1);

bool _unconfirmed(String raw) {
  final String s = raw.trim().toUpperCase();
  // The server sends "Unknown" when it has no reservation status; that is
  // the absence of a status, not a warning.
  if (s.isEmpty || s == 'UNKNOWN') return false;
  return !(s.startsWith('CNF') ||
      s.startsWith('CONFIRM') ||
      s.startsWith('COMPLETE'));
}

bool _chartPrepared(String raw) {
  final String s = raw.trim().toLowerCase();
  return s.contains('prepared') && !s.contains('not');
}

String _orDash(String v) => v.isEmpty ? '—' : v;

String _orRaw(String v, String raw) => v.isEmpty ? raw : v;
