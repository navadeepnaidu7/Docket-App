/// Clock arithmetic and wording shared by the train, bus and flight status
/// lines. Each status file decides what is true of its journey; this only says
/// it the same way.
library;

import '../domain/pass_activity_date.dart';

/// The muted opening words and the emphasised end of a status sentence.
typedef StatusLine = ({String lead, String emphasis});

/// How long after the scheduled time a train or coach still says "Boarding
/// now" before being treated as underway.
const Duration kBoardingGrace = Duration(minutes: 10);

const int minutesPerDay = 24 * 60;

final RegExp _clockPattern = RegExp(r'^(\d{1,2})[:.](\d{2})\s*([AaPp][Mm])?');

/// Minimal 12/24-hour parser for display times.
({int hour, int minute})? parseDisplayClock(String raw) {
  final Match? m = _clockPattern.firstMatch(raw.trim());
  if (m == null) return null;

  int hour = int.parse(m.group(1)!);
  final int minute = int.parse(m.group(2)!);
  if (minute > 59) return null;

  final String? meridiem = m.group(3)?.toLowerCase();
  if (meridiem != null) {
    if (hour < 1 || hour > 12) return null;
    if (meridiem == 'am') {
      if (hour == 12) hour = 0;
    } else if (hour != 12) {
      hour += 12;
    }
  } else if (hour > 23) {
    return null;
  }
  return (hour: hour, minute: minute);
}

/// "25 min", "2h 10m", "3h", "1d 15h".
String formatJourneyMinutes(int minutes) {
  if (minutes < 60) return '$minutes min';
  if (minutes >= minutesPerDay) {
    final int days = minutes ~/ minutesPerDay;
    final int hours = (minutes % minutesPerDay) ~/ 60;
    return hours == 0 ? '${days}d' : '${days}d ${hours}h';
  }
  final int hours = minutes ~/ 60;
  final int rest = minutes % 60;
  return rest == 0 ? '${hours}h' : '${hours}h ${rest}m';
}

/// Best-effort instant: the ISO field when present, otherwise the display date
/// with the display time folded in.
///
/// [PassActivityDate.parse] on the date alone lands on midnight, which would
/// make every same-day countdown read hours early.
DateTime? journeyInstant(String? iso, String date, String time) {
  final DateTime? exact = PassActivityDate.parse(iso);
  if (exact != null) return exact;

  final DateTime? day = PassActivityDate.parse(date);
  if (day == null) return null;

  final ({int hour, int minute})? clock = parseDisplayClock(time);
  if (clock == null) return null;
  return DateTime(day.year, day.month, day.day, clock.hour, clock.minute);
}

/// Calendar days from [from] to [to], each read on its own wall clock.
///
/// Counted in UTC, where every day is 24 hours long.
int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Days an arrival lands past its departure, for the overnight marker. Returns
/// 0 when either is unknown — an unmarked arrival beats a wrong one.
int arrivalDayOffset(DateTime? depart, DateTime? arrive) {
  if (depart == null || arrive == null) return 0;
  final int days = calendarDaysBetween(depart, arrive);
  return days > 0 ? days : 0;
}

/// "Departs in 3h", "Departs tomorrow", "Departs in 4 days".
///
/// [days] is the calendar distance, passed in because a flight counts it at the
/// departure airport and not on the phone.
StatusLine departureCountdown(Duration left, int days) {
  if (left.inMinutes < 1) return (lead: 'Departs', emphasis: 'now');
  // Hours read better than "tomorrow" for a short overnight wait — a 06:00
  // departure seen at 22:00 is "8h" away, not a day.
  if (days == 0 || left.inHours < 12) {
    return (lead: 'Departs in', emphasis: formatJourneyMinutes(left.inMinutes));
  }
  if (days == 1) return (lead: 'Departs', emphasis: 'tomorrow');
  return (lead: 'Departs in', emphasis: '$days days');
}

/// [departureCountdown] on the phone's calendar, turning to "Boarding now" at
/// the scheduled time.
StatusLine groundCountdown(DateTime departure, DateTime now) {
  final Duration left = departure.difference(now);
  if (left.inSeconds <= 0) return (lead: '', emphasis: 'Boarding now');
  return departureCountdown(left, calendarDaysBetween(now, departure));
}

/// "[ahead] 2h 10m", or "[soon] now" inside the last minute.
StatusLine arrivalCountdown(
  Duration left, {
  String soon = 'Arriving',
  String ahead = 'Arrives in',
}) => left.inMinutes < 1
    ? (lead: soon, emphasis: 'now')
    : (lead: ahead, emphasis: formatJourneyMinutes(left.inMinutes));

/// Share of the journey behind [now], 0..1, or 0 when it cannot be known.
double journeyProgress(DateTime? departure, DateTime? arrival, DateTime now) {
  if (departure == null || arrival == null || !arrival.isAfter(departure)) {
    return 0;
  }
  final double total = arrival.difference(departure).inSeconds.toDouble();
  final double done = now.difference(departure).inSeconds.toDouble();
  return (done / total).clamp(0.0, 1.0).toDouble();
}
