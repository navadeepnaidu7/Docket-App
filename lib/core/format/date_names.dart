/// English month and weekday names, indexed from zero.
///
/// `intl` is not a dependency, so dates are formatted by hand. Look names up
/// with `date.month - 1` and `date.weekday - 1`.
abstract final class DateNames {
  static const List<String> months = <String>[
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

  static const List<String> monthsShort = <String>[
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

  static const List<String> weekdaysShort = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// Month number (1-12) for a token that starts with a month's first three
  /// letters, in any case, or null.
  static int? monthNumber(String token) => _prefixNumber(monthsShort, token);

  static bool isWeekday(String token) =>
      _prefixNumber(weekdaysShort, token) != null;

  static int? _prefixNumber(List<String> names, String token) {
    if (token.length < 3) return null;
    final String rest = token.substring(1, 3).toLowerCase();
    final int index = names.indexOf('${token[0].toUpperCase()}$rest');
    return index == -1 ? null : index + 1;
  }
}
