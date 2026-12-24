import 'pass_catalog.dart';

/// Resolves the real-world activity date of a pass (journey / show time).
///
/// Passes carry two date representations: optional machine-readable ISO fields
/// ([TrainPass.departAt], [MoviePass.showAt]) and the human display strings the
/// wallet actually renders. Backend payloads may omit the ISO fields entirely,
/// so archive sorting and month grouping have to fall back to parsing the
/// display form.
///
/// Pure Dart on purpose — `intl` is not a dependency, so month names and
/// formatting are hand-rolled and the whole class stays unit-testable.
abstract final class PassActivityDate {
  PassActivityDate._();

  static const List<String> _monthPrefixes = <String>[
    'jan',
    'feb',
    'mar',
    'apr',
    'may',
    'jun',
    'jul',
    'aug',
    'sep',
    'oct',
    'nov',
    'dec',
  ];

  static const List<String> _weekdayPrefixes = <String>[
    'mon',
    'tue',
    'wed',
    'thu',
    'fri',
    'sat',
    'sun',
  ];

  static const List<String> _monthsLong = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static const List<String> _monthsShort = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static final RegExp _digits = RegExp(r'^\d+$');
  static final RegExp _separators = RegExp(r'[\s,]+');
  static const List<int> _daysInMonth = <int>[
    0,
    31,
    28,
    31,
    30,
    31,
    30,
    31,
    31,
    30,
    31,
    30,
    31,
  ];

  static int _parseTwo(String s, int i) {
    final int a = s.codeUnitAt(i) - 48;
    final int b = s.codeUnitAt(i + 1) - 48;
    if (a < 0 || a > 9 || b < 0 || b > 9) return -1;
    return a * 10 + b;
  }

  static int _parseFour(String s, int i) {
    final int a = _parseTwo(s, i);
    final int b = _parseTwo(s, i + 2);
    if (a < 0 || b < 0) return -1;
    return a * 100 + b;
  }

  static bool _isValidYmd(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1) return false;
    var maxDay = _daysInMonth[m];
    if (m == 2 && (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0))) {
      maxDay = 29;
    }
    return d <= maxDay;
  }

  /// Fast zero-regex parser for standard ISO-8601 strings like
  /// `2030-01-02T18:30:00Z`, `2030-01-02T18:30:00.000Z`,
  /// `2030-01-02T18:30:00+05:30`, or `2030-01-02`.
  /// Returns `(parsed, handled)` where `handled == false` falls back to
  /// `DateTime.tryParse` for exotic formats.
  static (DateTime?, bool) _tryParseFastIso(String s, {required bool toLocal}) {
    final int len = s.length;
    if (len < 10 || s.codeUnitAt(4) != 45 || s.codeUnitAt(7) != 45) {
      return (null, false);
    }
    final int y = _parseFour(s, 0);
    final int mo = _parseTwo(s, 5);
    final int d = _parseTwo(s, 8);
    if (y < 0 || mo < 0 || d < 0) return (null, false);
    if (!_isValidYmd(y, mo, d)) return (null, true);
    if (len == 10) return (DateTime(y, mo, d), true);

    final int sep = s.codeUnitAt(10);
    if (sep != 84 && sep != 116 && sep != 32) return (null, false);
    if (len < 16 || s.codeUnitAt(13) != 58) return (null, false);
    final int h = _parseTwo(s, 11);
    final int mi = _parseTwo(s, 14);
    if (h < 0 || h > 23 || mi < 0 || mi > 59) return (null, false);

    var idx = 16;
    var sec = 0;
    var ms = 0;
    var us = 0;
    if (idx < len && s.codeUnitAt(idx) == 58) {
      if (idx + 3 > len) return (null, false);
      sec = _parseTwo(s, idx + 1);
      if (sec < 0 || sec > 59) return (null, false);
      idx += 3;
      if (idx < len && (s.codeUnitAt(idx) == 46 || s.codeUnitAt(idx) == 44)) {
        idx++;
        final int fracStart = idx;
        var frac = 0;
        var digits = 0;
        while (idx < len) {
          final int c = s.codeUnitAt(idx) - 48;
          if (c < 0 || c > 9) break;
          if (digits < 6) {
            frac = frac * 10 + c;
            digits++;
          }
          idx++;
        }
        if (idx == fracStart) return (null, false);
        while (digits < 6) {
          frac *= 10;
          digits++;
        }
        ms = frac ~/ 1000;
        us = frac % 1000;
      }
    }

    if (idx == len) {
      return (DateTime(y, mo, d, h, mi, sec, ms, us), true);
    }
    final int tzChar = s.codeUnitAt(idx);
    if ((tzChar == 90 || tzChar == 122) && idx + 1 == len) {
      final dt = DateTime.utc(y, mo, d, h, mi, sec, ms, us);
      return (toLocal ? dt.toLocal() : dt, true);
    }
    if (tzChar == 43 || tzChar == 45) {
      final int sign = tzChar == 45 ? -1 : 1;
      final int rem = len - idx - 1;
      int oh;
      int om = 0;
      if (rem == 2) {
        oh = _parseTwo(s, idx + 1);
      } else if (rem == 4) {
        oh = _parseTwo(s, idx + 1);
        om = _parseTwo(s, idx + 3);
      } else if (rem == 5 && s.codeUnitAt(idx + 3) == 58) {
        oh = _parseTwo(s, idx + 1);
        om = _parseTwo(s, idx + 4);
      } else {
        return (null, false);
      }
      if (oh < 0 || oh > 23 || om < 0 || om > 59) return (null, false);
      final int offsetMinutes = sign * (oh * 60 + om);
      final dt = DateTime.utc(y, mo, d, h, mi - offsetMinutes, sec, ms, us);
      return (toLocal ? dt.toLocal() : dt, true);
    }
    return (null, false);
  }

  /// Parses an ISO 8601 instant keeping UTC when an offset/Z is present,
  /// avoiding per-item OS local timezone conversion syscalls for scheduling math.
  static DateTime? parseInstant(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final String trimmed =
        raw.codeUnitAt(0) <= 32 || raw.codeUnitAt(raw.length - 1) <= 32
        ? raw.trim()
        : raw;
    if (trimmed.isEmpty) return null;
    final (DateTime? fast, bool handled) = _tryParseFastIso(
      trimmed,
      toLocal: false,
    );
    if (handled) return fast;
    final DateTime? iso = DateTime.tryParse(trimmed);
    if (iso != null) {
      if (trimmed.length >= 10 &&
          trimmed.codeUnitAt(4) == 45 &&
          trimmed.codeUnitAt(7) == 45) {
        final int y = _parseFour(trimmed, 0);
        final int m = _parseTwo(trimmed, 5);
        final int d = _parseTwo(trimmed, 8);
        if (y >= 0 && m >= 0 && d >= 0 && !_isValidYmd(y, m, d)) return null;
      }
      return iso;
    }
    return null;
  }

  /// Best-effort activity instant for a pass, or null when nothing parses.
  ///
  /// Prefers the ISO field but falls through on a malformed one, so a bad
  /// `departAt` never hides a perfectly good display date.
  static DateTime? of(WalletPassItem item) => switch (item) {
    TrainPassItem(:final ticket) =>
      parse(ticket.departAt) ?? parse(ticket.date),
    MoviePassItem(:final pass) => parse(pass.showAt) ?? parse(pass.showDate),
    BusPassItem(:final pass) => parse(pass.departAt) ?? parse(pass.date),
    // The airport's calendar day, not the phone's: a 00:40 departure
    // files under the day printed on the pass.
    FlightPassItem(:final pass) => switch (pass.departAt?.local) {
      final DateTime l => DateTime(l.year, l.month, l.day, l.hour, l.minute),
      null => null,
    },
  };

  /// Parses an ISO 8601 instant or a display date, or returns null.
  ///
  /// Accepted display forms: `10 Jan 2024`, `03 Sep 2023`, `10 January 2024`,
  /// `Mon, 10 Feb 2025`, `Feb 10, 2025`.
  static DateTime? parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final String trimmed =
        raw.codeUnitAt(0) <= 32 || raw.codeUnitAt(raw.length - 1) <= 32
        ? raw.trim()
        : raw;
    if (trimmed.isEmpty) return null;

    // Fast path for standard ISO-8601 timestamps without RegExp or probe DateTime.
    final (DateTime? fast, bool handled) = _tryParseFastIso(
      trimmed,
      toLocal: true,
    );
    if (handled) return fast;

    // Fallback ISO parser for non-standard DateTime.tryParse formats.
    final DateTime? iso = DateTime.tryParse(trimmed);
    if (iso != null) {
      if (trimmed.length >= 10 &&
          trimmed.codeUnitAt(4) == 45 &&
          trimmed.codeUnitAt(7) == 45) {
        final int y = _parseFour(trimmed, 0);
        final int m = _parseTwo(trimmed, 5);
        final int d = _parseTwo(trimmed, 8);
        if (y >= 0 && m >= 0 && d >= 0 && !_isValidYmd(y, m, d)) return null;
      }
      return iso.toLocal();
    }

    final List<String> tokens = trimmed
        .split(_separators)
        .where((String t) => t.isNotEmpty)
        .toList();
    if (tokens.isNotEmpty && _isWeekday(tokens.first)) {
      tokens.removeAt(0);
    }
    if (tokens.length != 3) return null;

    return _assemble(day: tokens[0], month: tokens[1], year: tokens[2]) ??
        _assemble(day: tokens[1], month: tokens[0], year: tokens[2]);
  }

  /// Month section header, e.g. "February 2025".
  ///
  /// Always carries the year — an archive spans years by definition.
  static String monthLabel(DateTime date) =>
      '${_monthsLong[date.month - 1]} ${date.year}';

  /// Year section header, e.g. "2025".
  static String yearLabel(DateTime date) => '${date.year}';

  /// Compact card date, e.g. "10 Feb". The section header carries the year.
  static String shortDayLabel(DateTime date) =>
      '${date.day} ${_monthsShort[date.month - 1]}';

  /// Full day label, e.g. "10 Jan 2024".
  static String dayLabel(DateTime date) =>
      '${date.day} ${_monthsShort[date.month - 1]} ${date.year}';

  static bool _isWeekday(String token) {
    if (token.length < 3) return false;
    return _weekdayPrefixes.contains(token.substring(0, 3).toLowerCase());
  }

  static DateTime? _assemble({
    required String day,
    required String month,
    required String year,
  }) {
    final int? d = _intToken(day);
    if (d == null || d < 1 || d > 31) return null;
    final int? m = _monthFromToken(month);
    if (m == null) return null;
    final int? y = _yearFromToken(year);
    if (y == null) return null;

    // DateTime rolls invalid days over silently: DateTime(2024, 1, 32) is
    // 1 Feb 2024. Round-trip the components to reject that.
    final DateTime resolved = DateTime(y, m, d);
    if (resolved.year != y || resolved.month != m || resolved.day != d) {
      return null;
    }
    return resolved;
  }

  /// Month index (1-12) from a name or prefix: `Jan` and `January` both work.
  static int? _monthFromToken(String token) {
    if (token.length < 3) return null;
    final int index = _monthPrefixes.indexOf(
      token.substring(0, 3).toLowerCase(),
    );
    return index == -1 ? null : index + 1;
  }

  static int? _yearFromToken(String token) {
    final int? value = _intToken(token);
    if (value == null) return null;
    if (token.length == 4) return value;
    if (token.length == 2) return 2000 + value;
    return null;
  }

  /// Digits only, so `+5` and `1a` are rejected rather than coerced.
  static int? _intToken(String token) =>
      _digits.hasMatch(token) ? int.tryParse(token) : null;
}
