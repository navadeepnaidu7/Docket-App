import 'flight_format.dart';
import 'flight_pass_models.dart';
import 'pass_activity_date.dart';
import 'pass_catalog.dart';
import 'pass_status.dart';

String passTitle(WalletPassItem item) => switch (item) {
  TrainPassItem(:final ticket) => _nonempty(ticket.trainTitle, 'Train ticket'),
  MoviePassItem(:final pass) => _nonempty(pass.movieTitle, 'Movie ticket'),
  BusPassItem(:final pass) => _nonempty(pass.operator, 'Bus ticket'),
  FlightPassItem(:final pass) => _nonempty(
    _join([pass.airline, pass.flightNumber]),
    'Flight',
  ),
};

String passWhenLabel(WalletPassItem item) {
  final (String, String) display = switch (item) {
    TrainPassItem(:final ticket) => (ticket.date, ticket.departTime),
    MoviePassItem(:final pass) => (pass.showDate, pass.showTime),
    BusPassItem(:final pass) => (pass.date, pass.departTime),
    FlightPassItem(:final pass) => (
      FlightFormat.date(pass.departAt),
      FlightFormat.time(pass.departAt),
    ),
  };
  final start = passStartTime(item);
  return _join([
    display.$1.trim().isEmpty && start != null
        ? PassActivityDate.dayLabel(start)
        : display.$1,
    display.$2.trim().isEmpty && start != null
        ? '${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')}'
        : display.$2,
  ]);
}

String passPlaceLabel(WalletPassItem item) => switch (item) {
  TrainPassItem(:final ticket) => _join([
    ticket.fromName,
    ticket.toName,
  ], ' → '),
  MoviePassItem(:final pass) => pass.cinemaName,
  BusPassItem(:final pass) => _join([
    pass.resolvedFromCity,
    pass.resolvedToCity,
  ], ' → '),
  FlightPassItem(:final pass) => _join([
    pass.origin.displayCity,
    pass.destination.displayCity,
  ], ' → '),
};

String _nonempty(String value, String fallback) =>
    value.trim().isEmpty ? fallback : value.trim();
String _join(List<String> values, [String separator = ' · ']) => values
    .map((value) => value.trim())
    .where((value) => value.isNotEmpty)
    .join(separator);

final RegExp _isoTimeRe = RegExp(r'[Tt ]\d{2}:\d{2}');
final RegExp _clockTimeRe = RegExp(
  r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$',
  caseSensitive: false,
);

bool _hasIsoTime(String s) {
  // Fast path for standard YYYY-MM-DDTHH:MM...
  if (s.length >= 16) {
    final int sep = s.codeUnitAt(10);
    if ((sep == 84 || sep == 116 || sep == 32) &&
        s.codeUnitAt(13) == 58 &&
        s.codeUnitAt(11) >= 48 &&
        s.codeUnitAt(11) <= 57 &&
        s.codeUnitAt(12) >= 48 &&
        s.codeUnitAt(12) <= 57 &&
        s.codeUnitAt(14) >= 48 &&
        s.codeUnitAt(14) <= 57 &&
        s.codeUnitAt(15) >= 48 &&
        s.codeUnitAt(15) <= 57) {
      return true;
    }
  }
  return _isoTimeRe.hasMatch(s);
}

/// Same semantics as [passStartTime], but keeps UTC instants as UTC without
/// converting through the host OS local timezone table.
DateTime? passStartInstant(WalletPassItem item) {
  if (item case FlightPassItem(:final pass)) {
    return pass.departAt?.instant;
  }
  final String? isoRaw = switch (item) {
    TrainPassItem(:final ticket) => ticket.departAt,
    MoviePassItem(:final pass) => pass.showAt,
    BusPassItem(:final pass) => pass.departAt,
    FlightPassItem() => null,
  };
  if (isoRaw != null && isoRaw.isNotEmpty && _hasIsoTime(isoRaw)) {
    final parsed = PassActivityDate.parseInstant(isoRaw);
    if (parsed != null) return parsed;
  }
  return passStartTime(item);
}

/// Only claims an upcoming time when both a date and a time are available.
/// Date-only values must not silently become a midnight departure.
DateTime? passStartTime(WalletPassItem item) {
  // Flights carry a zoned instant, so no display-string fallback is needed.
  if (item case FlightPassItem(:final pass)) {
    return pass.departAt?.instant.toLocal();
  }
  final (String?, String) raw = switch (item) {
    TrainPassItem(:final ticket) => (ticket.departAt, ticket.departTime),
    MoviePassItem(:final pass) => (pass.showAt, pass.showTime),
    BusPassItem(:final pass) => (pass.departAt, pass.departTime),
    FlightPassItem() => (null, ''),
  };
  final String? isoRaw = raw.$1;
  if (isoRaw != null && isoRaw.isNotEmpty && _hasIsoTime(isoRaw)) {
    final parsed = PassActivityDate.parse(isoRaw);
    if (parsed != null) return parsed;
  }
  final date = PassActivityDate.of(item);
  if (date == null) return null;
  final String clockRaw = raw.$2.trim();
  if (clockRaw.isEmpty) return null;
  final match = _clockTimeRe.firstMatch(clockRaw);
  if (match == null) return null;
  var hour = int.parse(match[1]!);
  final minute = int.parse(match[2]!);
  final meridiem = match[3]?.toUpperCase();
  if (minute > 59 || (meridiem == null ? hour > 23 : hour < 1 || hour > 12)) {
    return null;
  }
  if (meridiem != null) hour = hour % 12 + (meridiem == 'PM' ? 12 : 0);
  return DateTime(date.year, date.month, date.day, hour, minute);
}

WalletPassItem? nextUpcomingPass(List<WalletPassItem> items, DateTime now) {
  WalletPassItem? next;
  DateTime? soonest;
  for (final item in items) {
    if (item.status != TicketStatus.active) continue;
    if (item case TrainPassItem(:final ticket)) {
      if (ticket.runState == TrainRunState.cancelled ||
          ticket.runState == TrainRunState.arrived) {
        continue;
      }
    }
    if (item case FlightPassItem(:final pass)) {
      final FlightLiveState? state = pass.live?.state;
      if (state == FlightLiveState.cancelled || (state?.hasDeparted ?? false)) {
        continue;
      }
    }
    final start = passStartTime(item);
    if (start == null || start.isBefore(now)) continue;
    if (soonest == null || start.isBefore(soonest)) {
      next = item;
      soonest = start;
    }
  }
  return next;
}
