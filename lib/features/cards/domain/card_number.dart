/// Digits of a card number, expiry checks, and the network those digits name.
///
/// The network is the issuer identification number, the first 6 to 8 digits.
/// The Luhn check only says the number is well formed. It never names Visa,
/// Mastercard, or RuPay.
library;

enum CardNetwork {
  visa,
  mastercard,
  rupay,
  amex,
  discover,
  unionpay,
  jcb,
  diners,
}

extension CardNetworkInfo on CardNetwork {
  String get label => switch (this) {
    CardNetwork.visa => 'Visa',
    CardNetwork.mastercard => 'Mastercard',
    CardNetwork.rupay => 'RuPay',
    CardNetwork.amex => 'American Express',
    CardNetwork.discover => 'Discover',
    CardNetwork.unionpay => 'UnionPay',
    CardNetwork.jcb => 'JCB',
    CardNetwork.diners => 'Diners Club',
  };

  int get securityCodeLength => this == CardNetwork.amex ? 4 : 3;

  List<int> get numberLengths => switch (this) {
    CardNetwork.visa => const [13, 16, 18, 19],
    CardNetwork.mastercard || CardNetwork.rupay => const [16],
    CardNetwork.amex => const [15],
    CardNetwork.discover => const [16, 19],
    CardNetwork.unionpay => const [14, 15, 16, 17, 18, 19],
    CardNetwork.jcb => const [16, 17, 18, 19],
    CardNetwork.diners => const [14, 16, 19],
  };
}

final RegExp _cardExpiryRe = RegExp(
  r'^(0[1-9]|1[0-2])\s*/\s*(\d{2}|\d{4})$',
);

/// Digits only, in the order they were printed.
/// Fast-path returns [value] without allocation when it already contains only digits.
String cardDigits(String value) {
  final int n = value.length;
  var firstNonDigit = -1;
  for (var i = 0; i < n; i++) {
    final int u = value.codeUnitAt(i);
    if (u < 48 || u > 57) {
      firstNonDigit = i;
      break;
    }
  }
  if (firstNonDigit == -1) return value;
  final sb = StringBuffer();
  if (firstNonDigit > 0) sb.write(value.substring(0, firstNonDigit));
  for (var i = firstNonDigit + 1; i < n; i++) {
    final int u = value.codeUnitAt(i);
    if (u >= 48 && u <= 57) sb.writeCharCode(u);
  }
  return sb.toString();
}

/// Network-specific grouping, including Amex's 4-6-5 pattern.
String groupedCardNumber(String digits) {
  final String clean = cardDigits(digits);
  final StringBuffer out = StringBuffer();
  final CardNetwork? network = detectCardNetwork(clean);
  final List<int> gaps =
      network == CardNetwork.amex ||
          (network == CardNetwork.diners && clean.length <= 14)
      ? const [4, 10]
      : const [4, 8, 12, 16];
  for (int i = 0; i < clean.length; i++) {
    if (gaps.contains(i)) out.write(' ');
    out.write(clean[i]);
  }
  return out.toString();
}

String cardLastFour(String digits) {
  final String clean = cardDigits(digits);
  if (clean.length <= 4) return clean;
  return clean.substring(clean.length - 4);
}

/// Standard Luhn checksum. An empty string is not a card number.
bool luhnValid(String digits) {
  final String clean = cardDigits(digits);
  if (clean.length < 13 || clean.length > 19) return false;
  var sum = 0;
  var doubleIt = false;
  for (var i = clean.length - 1; i >= 0; i--) {
    final int code = clean.codeUnitAt(i);
    if (code < 48 || code > 57) return false;
    var n = code - 48;
    if (doubleIt) {
      n *= 2;
      if (n > 9) n -= 9;
    }
    sum += n;
    doubleIt = !doubleIt;
  }
  return sum % 10 == 0;
}

int _prefixInt(String digits, int width) {
  if (digits.length < width) return -1;
  var v = 0;
  for (var i = 0; i < width; i++) {
    v = v * 10 + (digits.codeUnitAt(i) - 48);
  }
  return v;
}

/// RuPay owns slices inside ranges that also contain other networks.
///
/// `6` covers Discover and UnionPay. A card is RuPay only inside these slices.
bool _isRuPay(String digits) {
  final int p6 = _prefixInt(digits, 6);
  if (p6 < 0) return false;
  return (p6 >= 508500 && p6 <= 508999) ||
      (p6 >= 606985 && p6 <= 606999) ||
      (p6 >= 607000 && p6 <= 607984) ||
      (p6 >= 608000 && p6 <= 608999) ||
      (p6 >= 652150 && p6 <= 652999) ||
      (p6 >= 653000 && p6 <= 653149);
}

/// The network named by the number, or null when the digits are outside the
/// offline table. A null result is not a guess the caller may overwrite a
/// later range hit with.
CardNetwork? matchCardNetwork(String raw) {
  final String digits = cardDigits(raw);
  final CardNetwork? network = _detectCardNetworkDigits(digits);
  return network != null && network.numberLengths.contains(digits.length)
      ? network
      : null;
}

/// Prefix identification while typing. Full length and checksum are separate.
/// Added ranges/lengths follow Braintree's credit-card-type card-types table.
/// RuPay's more specific six-digit slices take precedence over Discover's 65.
CardNetwork? detectCardNetwork(String raw) =>
    _detectCardNetworkDigits(cardDigits(raw));

CardNetwork? _detectCardNetworkDigits(String digits) {
  if (digits.isEmpty) return null;
  if (_isRuPay(digits)) return CardNetwork.rupay;
  final int p2 = _prefixInt(digits, 2);
  final int p4 = _prefixInt(digits, 4);
  if ((p2 >= 51 && p2 <= 55) || (p4 >= 2221 && p4 <= 2720)) {
    return CardNetwork.mastercard;
  }
  if (digits.codeUnitAt(0) == 52) return CardNetwork.visa; // '4'
  if (p2 == 34 || p2 == 37) return CardNetwork.amex;
  final int p3 = _prefixInt(digits, 3);
  if (p4 == 6011 || (p3 >= 644 && p3 <= 649) || p2 == 65) {
    return CardNetwork.discover;
  }
  if ((p4 >= 3528 && p4 <= 3589) || p4 == 2131 || p4 == 1800) {
    return CardNetwork.jcb;
  }
  if ((p3 >= 300 && p3 <= 305) || p2 == 36 || p2 == 38 || p2 == 39) {
    return CardNetwork.diners;
  }
  if (p3 == 620 ||
      (p3 >= 623 && p3 <= 626) ||
      p3 == 810 ||
      p4 == 6270 ||
      p4 == 6272 ||
      p4 == 6276 ||
      (p4 >= 6282 && p4 <= 6289) ||
      (p4 >= 6291 && p4 <= 6292) ||
      (p4 >= 8110 && p4 <= 8171)) {
    return CardNetwork.unionpay;
  }
  final int p5 = _prefixInt(digits, 5);
  if ((p5 >= 62100 && p5 <= 62182) ||
      (p5 >= 62184 && p5 <= 62197) ||
      (p5 >= 62200 && p5 <= 62205) ||
      (p5 >= 62207 && p5 <= 62209)) {
    return CardNetwork.unionpay;
  }
  final int p6 = _prefixInt(digits, 6);
  if ((p6 >= 622010 && p6 <= 622999) ||
      (p6 >= 627700 && p6 <= 627779) ||
      (p6 >= 627781 && p6 <= 627799)) {
    return CardNetwork.unionpay;
  }
  return null;
}

bool cardNumberValid(String raw) {
  final String digits = cardDigits(raw);
  final CardNetwork? detected = _detectCardNetworkDigits(digits);
  return luhnValid(digits) &&
      (detected == null || detected.numberLengths.contains(digits.length));
}

/// The network the face draws. A range hit always wins over a manual pick.
CardNetwork? effectiveCardNetwork(String raw, CardNetwork? manual) {
  return matchCardNetwork(raw) ?? manual;
}

/// Parses `MM/YY` or `MM/YYYY`. Empty is allowed. Anything else is rejected.
(int, int)? parseCardExpiry(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final RegExpMatch? match = _cardExpiryRe.firstMatch(trimmed);
  if (match == null) return null;
  final int month = int.parse(match.group(1)!);
  final int yearPart = int.parse(match.group(2)!);
  final int year = yearPart < 100 ? 2000 + yearPart : yearPart;
  return (month, year);
}

String formatCardExpiry(int month, int year) {
  final String mm = month.toString().padLeft(2, '0');
  final String yy = (year % 100).toString().padLeft(2, '0');
  return '$mm/$yy';
}

/// A card is expired once the calendar month of its expiry has ended.
bool cardExpiryPassed(int month, int year, DateTime now) {
  final DateTime end = DateTime(year, month + 1, 1);
  return !now.isBefore(end);
}
