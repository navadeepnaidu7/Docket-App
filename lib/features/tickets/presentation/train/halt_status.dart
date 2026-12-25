/// Compact delay wording: "12 min", "1 hr", "2 hr 5 min".
String formatDelay(int minutes) {
  if (minutes < 60) return '$minutes min';
  final int hours = minutes ~/ 60;
  final int rest = minutes % 60;
  if (rest == 0) return '$hours hr';
  return '$hours hr $rest min';
}
