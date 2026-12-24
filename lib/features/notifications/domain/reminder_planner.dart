import 'package:timezone/timezone.dart' as tz;

import '../../tickets/domain/pass_catalog.dart';
import '../../tickets/domain/pass_display.dart';
import '../../tickets/domain/pass_status.dart';
import '../../tickets/domain/flight_pass_models.dart';
import '../../tickets/domain/train_booking_state.dart';
import 'notification_preferences.dart';

/// FNV-1a, independent of Dart's process-specific String.hashCode.
int notificationId(String identity) {
  var hash = 0x811c9dc5;
  final int len = identity.length;
  for (var i = 0; i < len; i++) {
    hash = ((hash ^ identity.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// FNV-1a state after hashing `'reminder:'`.
final int _reminderPrefixHash = () {
  var hash = 0x811c9dc5;
  const prefix = 'reminder:';
  for (var i = 0; i < prefix.length; i++) {
    hash = ((hash ^ prefix.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
  }
  return hash;
}();

int _reminderNotificationId(String firstId) {
  var hash = _reminderPrefixHash;
  final int len = firstId.length;
  for (var i = 0; i < len; i++) {
    hash = ((hash ^ firstId.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

final RegExp _clockRe = RegExp(
  r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$',
  caseSensitive: false,
);
final RegExp _isoClockRe = RegExp(r'[Tt ](\d{2}):(\d{2})');

class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.ticketId,
    required this.at,
    required this.title,
    required this.body,
  });
  final int id;
  final String ticketId, title, body;
  final DateTime at;
  String get fingerprint =>
      '$ticketId|${at.toUtc().toIso8601String()}|$title|$body';
}

bool reminderEligible(WalletPassItem item) {
  if (item.status != TicketStatus.active) return false;
  if (item case TrainPassItem(:final ticket)) {
    if (ticket.runState == TrainRunState.cancelled ||
        ticket.runState == TrainRunState.arrived ||
        TrainBookingState.classify(ticket.bookingStatus) ==
            TrainBookingState.cancelled) {
      return false;
    }
  }
  if (item case FlightPassItem(:final pass)) {
    if (pass.live?.state == FlightLiveState.cancelled ||
        (pass.live?.state.hasDeparted ?? false)) {
      return false;
    }
  }
  return true;
}

/// Reads only genuine start times. Flights in a trip produce a reminder for the
/// first upcoming leg only; subsequent reconciliations advance to the next leg.
DateTime? reminderStart(WalletPassItem item, DateTime now) {
  if (item case FlightPassItem(:final pass)) {
    final upcoming =
        pass.trip?.legs
            .where((l) => l.departAt?.instant.isAfter(now) ?? false)
            .toList()
          ?..sort((a, b) => a.departAt!.instant.compareTo(b.departAt!.instant));
    if (upcoming != null &&
        upcoming.isNotEmpty &&
        upcoming.first.id != item.id) {
      return null;
    }
  }
  return passStartInstant(item);
}

String _event(WalletPassItem item) {
  // An unknown venue/station cannot establish that two passes share an event.
  final place = switch (item) {
    MoviePassItem(:final pass) => pass.cinemaName,
    TrainPassItem(:final ticket) =>
      ticket.fromCode.isEmpty ? ticket.fromName : ticket.fromCode,
    BusPassItem(:final pass) => pass.boardingLocation,
    FlightPassItem(:final pass) => pass.origin.code,
  };
  if (place.trim().isEmpty) return '${item.kind.name}|${item.id}';
  return switch (item) {
    MoviePassItem(:final pass) =>
      'movie|${pass.movieTitle}|${pass.cinemaName}|${pass.cinemaAddress}|${pass.screen}',
    TrainPassItem(:final ticket) =>
      'train|${ticket.trainNumber}|${ticket.fromCode}|${ticket.toCode}',
    BusPassItem(:final pass) =>
      'bus|${pass.operator}|${pass.boardingLocation}|${pass.dropLocation}',
    FlightPassItem(:final pass) =>
      'flight|${pass.flightNumber}|${pass.origin.code}|${pass.destination.code}',
  };
}

String _displayClock(WalletPassItem item, DateTime start) {
  if (item case FlightPassItem(:final pass)) {
    final wall = pass.departAt!.local;
    return NotificationPreferences.clock(wall.hour * 60 + wall.minute);
  }
  final String rawClock;
  final String? rawIso;
  switch (item) {
    case TrainPassItem(:final ticket):
      rawClock = ticket.departTime;
      rawIso = ticket.departAt;
    case MoviePassItem(:final pass):
      rawClock = pass.showTime;
      rawIso = pass.showAt;
    case BusPassItem(:final pass):
      rawClock = pass.departTime;
      rawIso = pass.departAt;
    case FlightPassItem():
      rawClock = '';
      rawIso = null;
  }
  if (rawClock.isNotEmpty) {
    final trimmed = rawClock.trim();
    if (trimmed.isNotEmpty) {
      final clock = _clockRe.firstMatch(trimmed);
      if (clock != null) {
        var hour = int.parse(clock[1]!);
        final minute = int.parse(clock[2]!);
        final meridiem = clock[3]?.toUpperCase();
        if (minute < 60 &&
            (meridiem == null ? hour < 24 : hour >= 1 && hour <= 12)) {
          if (meridiem != null) hour = hour % 12 + (meridiem == 'PM' ? 12 : 0);
          return NotificationPreferences.clock(hour * 60 + minute);
        }
      }
    }
  }
  // An explicit machine offset defines the event clock even when the phone is
  // abroad. DateTime.toLocal is right for scheduling, not for this label.
  if (rawIso != null && rawIso.length >= 16) {
    final int sep = rawIso.codeUnitAt(10);
    if ((sep == 84 || sep == 116 || sep == 32) && rawIso.codeUnitAt(13) == 58) {
      final int h1 = rawIso.codeUnitAt(11) - 48;
      final int h2 = rawIso.codeUnitAt(12) - 48;
      final int m1 = rawIso.codeUnitAt(14) - 48;
      final int m2 = rawIso.codeUnitAt(15) - 48;
      if (h1 >= 0 &&
          h1 <= 9 &&
          h2 >= 0 &&
          h2 <= 9 &&
          m1 >= 0 &&
          m1 <= 9 &&
          m2 >= 0 &&
          m2 <= 9) {
        final int hh = h1 * 10 + h2;
        final int mm = m1 * 10 + m2;
        if (hh < 24 && mm < 60) {
          return rawIso.substring(11, 16);
        }
      }
    }
    final iso = _isoClockRe.firstMatch(rawIso);
    if (iso != null && int.parse(iso[1]!) < 24 && int.parse(iso[2]!) < 60) {
      return '${iso[1]}:${iso[2]}';
    }
  } else if (rawIso != null && rawIso.isNotEmpty) {
    final iso = _isoClockRe.firstMatch(rawIso);
    if (iso != null && int.parse(iso[1]!) < 24 && int.parse(iso[2]!) < 60) {
      return '${iso[1]}:${iso[2]}';
    }
  }
  final localStart = start.isUtc ? start.toLocal() : start;
  return NotificationPreferences.clock(localStart.hour * 60 + localStart.minute);
}

String _joinDot2(String a, String b) {
  if (a.isEmpty) return b;
  if (b.isEmpty) return a;
  return '$a · $b';
}

String _joinDot3(String a, String b, String c) {
  if (a.isEmpty) return _joinDot2(b, c);
  if (b.isEmpty) return _joinDot2(a, c);
  if (c.isEmpty) return '$a · $b';
  return '$a · $b · $c';
}

/// Pure planner. [firstSeen] is persisted by the scheduler; no model exposes an
/// added timestamp. Missing entries are treated as newly seen, never as old.
List<PlannedReminder> planReminders({
  required List<WalletPassItem> passes,
  required NotificationPreferences preferences,
  required Map<String, DateTime> firstSeen,
  required DateTime now,
  required tz.Location deviceZone,
  Set<String> excludedIds = const {},
}) {
  if (!preferences.tripReminders || passes.isEmpty) return [];
  final int nowMicros = now.microsecondsSinceEpoch;
  final bool hasExcluded = excludedIds.isNotEmpty;
  final candidates = <({WalletPassItem item, DateTime start, int startMicros})>[];
  for (final item in passes) {
    final id = item.id;
    if (id.isEmpty || (id.codeUnitAt(0) <= 32 && id.trim().isEmpty)) continue;
    if ((hasExcluded && excludedIds.contains(id)) || !reminderEligible(item)) {
      continue;
    }
    final start = reminderStart(item, now);
    if (start != null) {
      final int micros = start.microsecondsSinceEpoch;
      if (micros > nowMicros) {
        candidates.add((item: item, start: start, startMicros: micros));
      }
    }
  }
  if (candidates.isEmpty) return [];
  if (candidates.length > 1) {
    candidates.sort((a, b) {
      final c = a.startMicros.compareTo(b.startMicros);
      return c != 0 ? c : a.item.id.compareTo(b.item.id);
    });
  }
  // Starts are sorted. Once an event outgrows its ten-minute window no
  // later candidate can join that group. Keep the original chronological
  // group order separately, including interleaved events.
  const int tenMinMicros = 10 * Duration.microsecondsPerMinute;
  const int fifteenMinMicros = 15 * Duration.microsecondsPerMinute;
  final groupFirst = <({WalletPassItem item, DateTime start, int startMicros})>[];
  final groupExtra =
      <List<({WalletPassItem item, DateTime start, int startMicros})>?>[];
  final latestGroup = <String, int>{};
  for (final candidate in candidates) {
    final event = _event(candidate.item);
    final index = latestGroup[event];
    if (index == null ||
        candidate.startMicros - groupFirst[index].startMicros > tenMinMicros) {
      latestGroup[event] = groupFirst.length;
      groupFirst.add(candidate);
      groupExtra.add(null);
    } else {
      (groupExtra[index] ??= []).add(candidate);
    }
  }
  final bool quietActive =
      preferences.quietEnabled &&
      preferences.quietStart != preferences.quietEnd;
  final int quietStart = preferences.quietStart;
  final int quietEnd = preferences.quietEnd;
  final bool hasFirstSeen = firstSeen.isNotEmpty;
  final result = <PlannedReminder>[];
  for (var gi = 0; gi < groupFirst.length; gi++) {
    final firstCandidate = groupFirst[gi];
    final start = firstCandidate.start;
    final int startMicros = firstCandidate.startMicros;
    final lead = preferences.leads[firstCandidate.item.kind] ?? 0;
    if (lead == 0) continue;
    var at = DateTime.fromMicrosecondsSinceEpoch(
      startMicros - lead * Duration.microsecondsPerMinute,
      isUtc: start.isUtc,
    );
    var shifted = false;
    if (quietActive) {
      final local = tz.TZDateTime.from(at, deviceZone);
      final minutes = local.hour * 60 + local.minute;
      final inside = quietStart < quietEnd
          ? minutes >= quietStart && minutes < quietEnd
          : minutes >= quietStart || minutes < quietEnd;
      if (inside) {
        // Fire on the evening this quiet period began: the night before for an
        // early departure, the same evening for a late show. Quiet hours that
        // begin before 21:00 move it to their start instead.
        final beganYesterday = quietStart > quietEnd && minutes < quietEnd;
        final quietBegin = tz.TZDateTime(
          deviceZone,
          local.year,
          local.month,
          local.day - (beganYesterday ? 1 : 0),
          quietStart ~/ 60,
          quietStart % 60,
        );
        final nine = tz.TZDateTime(
          deviceZone,
          quietBegin.year,
          quietBegin.month,
          quietBegin.day,
          21,
        );
        final evening = nine.isBefore(quietBegin) ? nine : quietBegin;
        var end = tz.TZDateTime(
          deviceZone,
          local.year,
          local.month,
          local.day,
          quietEnd ~/ 60,
          quietEnd % 60,
        );
        if (!end.isAfter(local)) {
          end = tz.TZDateTime(
            deviceZone,
            local.year,
            local.month,
            local.day + 1,
            quietEnd ~/ 60,
            quietEnd % 60,
          );
        }
        at = evening.isAfter(now) ? evening : end;
        shifted = true;
      }
    }
    final int atMicros = at.microsecondsSinceEpoch;
    if (atMicros <= nowMicros || atMicros >= startMicros) continue;
    WalletPassItem? item;
    String? firstId;
    int count = 0;
    final extra = groupExtra[gi];
    if (extra == null) {
      final id = firstCandidate.item.id;
      final seenMicros = hasFirstSeen
          ? (firstSeen[id]?.microsecondsSinceEpoch ?? nowMicros)
          : nowMicros;
      if (atMicros - seenMicros < fifteenMinMicros) continue;
      item = firstCandidate.item;
      firstId = id;
      count = 1;
    } else {
      final id0 = firstCandidate.item.id;
      final seen0 = hasFirstSeen
          ? (firstSeen[id0]?.microsecondsSinceEpoch ?? nowMicros)
          : nowMicros;
      if (atMicros - seen0 >= fifteenMinMicros) {
        item = firstCandidate.item;
        firstId = id0;
        count = 1;
      }
      for (final member in extra) {
        final id = member.item.id;
        final seenMicros = hasFirstSeen
            ? (firstSeen[id]?.microsecondsSinceEpoch ?? nowMicros)
            : nowMicros;
        if (atMicros - seenMicros < fifteenMinMicros) continue;
        // Content follows start order, the stable reminder id follows id order.
        item ??= member.item;
        if (firstId == null || id.compareTo(firstId) < 0) firstId = id;
        count++;
      }
      if (item == null) continue;
    }
    final clock = _displayClock(item, start);
    final title = switch (item) {
      MoviePassItem(:final pass) => '${pass.movieTitle} at $clock',
      TrainPassItem(:final ticket) =>
        'Train ${ticket.trainNumber} departs $clock',
      BusPassItem(:final pass) => '${pass.operator} departs $clock',
      FlightPassItem(:final pass) =>
        'Flight ${pass.flightNumber} to ${pass.destination.displayCity} at $clock',
    };
    final body = switch (item) {
      MoviePassItem(:final pass) => _joinDot3(
        pass.cinemaName,
        pass.screen,
        pass.seatListLabel,
      ),
      TrainPassItem(:final ticket) => _joinDot2(
        ticket.fromName,
        ticket.coachSeatLabel,
      ),
      BusPassItem(:final pass) => _joinDot2(
        pass.boardingPoint.isEmpty ? pass.boardingLocation : pass.boardingPoint,
        pass.seatDetails,
      ),
      FlightPassItem(:final pass) => pass.resolvedDepartTerminal.isEmpty
          ? pass.origin.displayCity
          : '${pass.origin.displayCity} · Terminal ${pass.resolvedDepartTerminal}',
    };
    final tomorrow =
        shifted &&
        tz.TZDateTime.from(start, deviceZone).day !=
            tz.TZDateTime.from(at, deviceZone).day;
    final finalTitle = count > 1
        ? (tomorrow ? '$count tickets - Tomorrow - $title' : '$count tickets - $title')
        : (tomorrow ? 'Tomorrow - $title' : title);
    result.add(
      PlannedReminder(
        id: _reminderNotificationId(firstId!),
        ticketId: item.id,
        at: at,
        title: finalTitle,
        body: body,
      ),
    );
  }
  return result;
}
