import 'dart:typed_data';

import '../../cards/domain/card_number.dart';
import '../../cards/domain/payment_card.dart';
import '../../ids/domain/id_document.dart';
import '../../passport/domain/passport_profile.dart';
import '../../tickets/domain/flight_format.dart';
import '../../tickets/domain/pass_catalog.dart';
import '../../tickets/domain/pass_display.dart';
import '../../tickets/domain/pass_share_summary.dart';
import '../../tickets/domain/pass_status.dart';

enum WalletSearchScope { all, documents, passes, archive }

/// Single-pass compact text & bitmask builder (zero RegExp, zero intermediate
/// lists). Strips all ASCII whitespace (`<= 0x20`) and `-` (`0x2D`) and
/// lowercases ASCII `A-Z`, matching `toLowerCase().replaceAll(RegExp(r'[\s-]+'), '')`.
final class _CompactBuilder {
  static Uint16List _buf = Uint16List(512);
  int _len = 0;
  int charMask = 0;
  int pairMask = 0;
  int _prev = -1;

  void reset() {
    _len = 0;
    charMask = 0;
    pairMask = 0;
    _prev = -1;
  }

  void _ensure(int extra) {
    final int need = _len + extra;
    if (need <= _buf.length) return;
    var nextLen = _buf.length * 2;
    while (nextLen < need) {
      nextLen *= 2;
    }
    final next = Uint16List(nextLen);
    next.setRange(0, _len, _buf);
    _buf = next;
  }

  @pragma('vm:prefer-inline')
  static int _charBit(int u) {
    if (u >= 97 && u <= 122) return 1 << (u - 87); // 'a'..'z' -> bits 10..35
    if (u >= 48 && u <= 57) return 1 << (u - 48); // '0'..'9' -> bits 0..9
    return 0;
  }

  @pragma('vm:prefer-inline')
  static bool _isSeparator(int u) =>
      u == 32 ||
      u == 45 ||
      u == 9 ||
      u == 10 ||
      u == 13 ||
      u == 11 ||
      u == 12 ||
      u == 0xA0;

  void writeLiteral(String lowerNoSep) {
    final int n = lowerNoSep.length;
    if (n == 0) return;
    _ensure(n);
    final buf = _buf;
    var len = _len;
    var cm = charMask;
    var pm = pairMask;
    var prev = _prev;
    for (var i = 0; i < n; i++) {
      final int u = lowerNoSep.codeUnitAt(i);
      buf[len++] = u;
      cm |= _charBit(u);
      if (prev >= 0) {
        pm |= 1 << (((prev * 31) + u) & 51);
      }
      prev = u;
    }
    _len = len;
    charMask = cm;
    pairMask = pm;
    _prev = prev;
  }

  void write(String raw) {
    final int n = raw.length;
    if (n == 0) return;
    _ensure(n);
    final buf = _buf;
    var len = _len;
    var cm = charMask;
    var pm = pairMask;
    var prev = _prev;
    for (var i = 0; i < n; i++) {
      var u = raw.codeUnitAt(i);
      if (_isSeparator(u)) continue;
      if (u >= 65 && u <= 90) {
        u += 32;
      } else if (u >= 128) {
        // Non-ASCII fallback for Unicode whitespace / casing.
        _len = len;
        charMask = cm;
        pairMask = pm;
        _prev = prev;
        _writeUnicodeTail(raw.substring(i));
        return;
      }
      buf[len++] = u;
      cm |= _charBit(u);
      if (prev >= 0) {
        pm |= 1 << (((prev * 31) + u) & 51);
      }
      prev = u;
    }
    _len = len;
    charMask = cm;
    pairMask = pm;
    _prev = prev;
  }

  void _writeUnicodeTail(String tail) {
    final String lowered = tail
        .toLowerCase()
        .replaceAll(WalletSearchEntry._separators, '');
    final int n = lowered.length;
    if (n == 0) return;
    _ensure(n);
    final buf = _buf;
    var len = _len;
    var cm = charMask;
    var pm = pairMask;
    var prev = _prev;
    for (var i = 0; i < n; i++) {
      final int u = lowered.codeUnitAt(i);
      buf[len++] = u;
      cm |= _charBit(u);
      if (prev >= 0) {
        pm |= 1 << (((prev * 31) + u) & 51);
      }
      prev = u;
    }
    _len = len;
    charMask = cm;
    pairMask = pm;
    _prev = prev;
  }

  String finish() => String.fromCharCodes(_buf, 0, _len);
}

final _CompactBuilder _sharedBuilder = _CompactBuilder();

bool _hasContent(String s) {
  final int n = s.length;
  for (var i = 0; i < n; i++) {
    if (s.codeUnitAt(i) > 32) return true;
  }
  return false;
}

/// Ephemeral display/search metadata. Never persists or logs queries or payloads.
abstract class WalletSearchEntry {
  WalletSearchEntry._();

  Object get item;
  String get title;
  String get subtitle;
  String get searchText;
  WalletSearchScope get scope;

  // The index lives only as long as this entry. A blank query never builds
  // share text or normalizes a single record.
  static final _separators = RegExp(r'[\s-]+');

  String? _compactCache;
  int _charMask = 0;
  int _pairMask = 0;

  void _ensureIndexed() {
    if (_compactCache != null) return;
    _sharedBuilder.reset();
    _writeCompact(_sharedBuilder);
    _compactCache = _sharedBuilder.finish();
    _charMask = _sharedBuilder.charMask;
    _pairMask = _sharedBuilder.pairMask;
  }

  void _writeCompact(_CompactBuilder b) {
    b.write(searchText);
  }

  factory WalletSearchEntry({
    required Object item,
    required String title,
    required String subtitle,
    required String searchText,
    required WalletSearchScope scope,
  }) = _SearchEntry;

  factory WalletSearchEntry.document(Object item) {
    final (String, String, String) fields = switch (item) {
      PassportProfile p => ('Passport', p.name, p.passportNumber),
      IdDocument d => (
        d.type == IdDocumentType.pan ? 'PAN Card' : 'Aadhaar Card',
        d.holderName,
        d.documentNumber,
      ),
      PaymentCard card => (
        card.displayBank,
        card.holderName,
        card.lastFour.isEmpty ? '' : '•••• ${card.lastFour}',
      ),
      _ => throw ArgumentError('Unsupported wallet document'),
    };
    return WalletSearchEntry(
      item: item,
      title: fields.$1,
      subtitle: [
        fields.$2,
        fields.$3,
      ].where((s) => s.trim().isNotEmpty).join(' · '),
      searchText: item is PaymentCard
          ? '${fields.$1} ${fields.$2} ${fields.$3} ${cardDigits(item.number)} ${item.network?.name ?? ''} ${item.kind.name}'
          : '${fields.$1} ${fields.$2} ${fields.$3}',
      scope: WalletSearchScope.documents,
    );
  }

  factory WalletSearchEntry.pass(WalletPassItem item) = _PassSearchEntry;
}

class _SearchEntry extends WalletSearchEntry {
  _SearchEntry({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.searchText,
    required this.scope,
  }) : super._();

  @override
  final Object item;
  @override
  final String title;
  @override
  final String subtitle;
  @override
  final String searchText;
  @override
  final WalletSearchScope scope;
}

// Archive rows can number in the hundreds. Only format dates and descriptions
// when a visible row needs them, independently of matching a query.
class _PassSearchEntry extends WalletSearchEntry {
  _PassSearchEntry(this.item) : super._();

  @override
  final WalletPassItem item;
  @override
  WalletSearchScope get scope => item.status == TicketStatus.expired
      ? WalletSearchScope.archive
      : WalletSearchScope.passes;
  @override
  late final String title = passTitle(item);
  @override
  late final String subtitle = [
    passPlaceLabel(item),
    passWhenLabel(item),
  ].where((s) => s.trim().isNotEmpty).join('\n');
  @override
  String get searchText =>
      '${passShareKindLabel(item)} ${buildPassShareText(item)}';

  @override
  void _writeCompact(_CompactBuilder b) {
    // Emits the exact same compacted tokens as
    // `'${passShareKindLabel(item)} ${buildPassShareText(item)}'`
    // without allocating intermediate lists, joined lines, or running RegExp.
    switch (item) {
      case MoviePassItem(:final pass):
        b.writeLiteral('movieticket');
        final bool hasTitle = _hasContent(pass.movieTitle);
        final bool hasSub = _hasContent(pass.movieSubtitle);
        final bool hasFmt = _hasContent(pass.format);
        final bool hasLang = _hasContent(pass.language);
        final bool hasDate = _hasContent(pass.showDate);
        final bool hasTime = _hasContent(pass.showTime);
        final bool hasVenue = _hasContent(pass.cinemaName);
        final bool hasAddr = _hasContent(pass.cinemaAddress);
        final bool hasScreen = _hasContent(pass.screen);
        final String seats = pass.seatListLabel;
        final bool hasSeats = _hasContent(seats);
        final bool hasBooking = _hasContent(pass.bookingId);
        if (hasTitle) b.write(pass.movieTitle);
        if (hasSub) b.write(pass.movieSubtitle);
        if (hasFmt && hasLang) {
          b.write(pass.format);
          b.writeLiteral('·');
          b.write(pass.language);
        } else if (hasFmt) {
          b.write(pass.format);
        } else if (hasLang) {
          b.write(pass.language);
        }
        if (hasDate || hasTime) {
          b.writeLiteral('show:');
          if (hasDate && hasTime) {
            b.write(pass.showDate);
            b.writeLiteral('·');
            b.write(pass.showTime);
          } else if (hasDate) {
            b.write(pass.showDate);
          } else {
            b.write(pass.showTime);
          }
        }
        if (hasVenue) {
          b.writeLiteral('venue:');
          b.write(pass.cinemaName);
        }
        if (hasAddr) {
          b.writeLiteral('address:');
          b.write(pass.cinemaAddress);
        }
        if (hasScreen) {
          b.writeLiteral('screen:');
          b.write(pass.screen);
        }
        if (hasSeats) {
          b.writeLiteral(pass.seatCount == 1 ? 'seat:' : 'seats:');
          b.write(seats);
        }
        if (hasBooking) {
          b.writeLiteral('bookingid:');
          b.write(pass.bookingId);
        }
      case TrainPassItem(:final ticket):
        b.writeLiteral('trainticket');
        final String title = ticket.trainTitle;
        if (_hasContent(title)) b.write(title);
        final bool hasFrom = _hasContent(ticket.fromName);
        final bool hasTo = _hasContent(ticket.toName);
        if (hasFrom && hasTo) {
          b.write(ticket.fromName);
          b.writeLiteral('to');
          b.write(ticket.toName);
        } else if (hasFrom) {
          b.write(ticket.fromName);
        } else if (hasTo) {
          b.write(ticket.toName);
        }
        _writeDotField(b, 'depart:', ticket.date, ticket.departTime);
        _writeDotField(b, 'arrive:', ticket.arrivalDate, ticket.arriveTime);
        if (_hasContent(ticket.ticketClass)) {
          b.writeLiteral('class:');
          b.write(ticket.ticketClass);
        }
        final String coaches = ticket.coachesListLabel;
        if (_hasContent(coaches)) {
          b.writeLiteral('coach:');
          b.write(coaches);
        }
        final String seats = ticket.seatsListLabel;
        if (_hasContent(seats)) {
          b.writeLiteral(ticket.passengerCount == 1 ? 'seat:' : 'seats:');
          b.write(seats);
        }
        if (ticket.passengers.isNotEmpty) {
          var wroteHeader = false;
          for (final p in ticket.passengers) {
            if (_hasContent(p.name)) {
              if (!wroteHeader) {
                b.writeLiteral(
                  ticket.passengerCount == 1 ? 'passenger:' : 'passengers:',
                );
                wroteHeader = true;
              } else {
                b.writeLiteral(',');
              }
              b.write(p.name);
            }
          }
        }
        if (_hasContent(ticket.pnr)) {
          b.writeLiteral('pnr:');
          b.write(ticket.pnr);
        }
        if (_hasContent(ticket.bookingId)) {
          b.writeLiteral('bookingid:');
          b.write(ticket.bookingId);
        }
      case BusPassItem(:final pass):
        b.writeLiteral('busticket');
        if (_hasContent(pass.operator)) b.write(pass.operator);
        final String from = pass.resolvedFromCity;
        final String to = pass.resolvedToCity;
        final bool hasFrom = _hasContent(from);
        final bool hasTo = _hasContent(to);
        if (hasFrom && hasTo) {
          b.write(from);
          b.writeLiteral('to');
          b.write(to);
        } else if (hasFrom) {
          b.write(from);
        } else if (hasTo) {
          b.write(to);
        }
        _writeDotField(b, 'depart:', pass.date, pass.departTime);
        _writeDotField(b, 'arrive:', pass.arrivalDate, pass.arriveTime);
        final String boarding = _hasContent(pass.boardingPoint)
            ? pass.boardingPoint
            : pass.boardingLocation;
        if (_hasContent(boarding)) {
          b.writeLiteral('boarding:');
          b.write(boarding);
        }
        if (_hasContent(pass.dropLocation)) {
          b.writeLiteral('drop:');
          b.write(pass.dropLocation);
        }
        if (_hasContent(pass.platform)) {
          b.writeLiteral('bay:');
          b.write(pass.platform);
        }
        if (_hasContent(pass.seatDetails)) {
          b.writeLiteral('seats:');
          b.write(pass.seatDetails);
        } else if (pass.passengers.isNotEmpty) {
          var wroteHeader = false;
          for (final p in pass.passengers) {
            if (_hasContent(p.seat)) {
              if (!wroteHeader) {
                b.writeLiteral('seats:');
                wroteHeader = true;
              } else {
                b.writeLiteral(',');
              }
              b.write(p.seat);
            }
          }
        }
        if (pass.passengers.isNotEmpty) {
          var wroteHeader = false;
          for (final p in pass.passengers) {
            if (_hasContent(p.name)) {
              if (!wroteHeader) {
                b.writeLiteral(
                  pass.passengers.length == 1 ? 'passenger:' : 'passengers:',
                );
                wroteHeader = true;
              } else {
                b.writeLiteral(',');
              }
              b.write(p.name);
            }
          }
        }
        if (_hasContent(pass.fare)) {
          b.writeLiteral('fare:');
          b.write(pass.fare);
        }
        if (_hasContent(pass.bookingId)) {
          b.writeLiteral('bookingid:');
          b.write(pass.bookingId);
        }
      case FlightPassItem(:final pass):
        b.writeLiteral('boardingpass');
        _writeDotField(b, null, pass.airline, pass.flightNumber);
        final String from = pass.origin.displayCity;
        final String to = pass.destination.displayCity;
        final bool hasFrom = _hasContent(from);
        final bool hasTo = _hasContent(to);
        if (hasFrom && hasTo) {
          b.write(from);
          b.writeLiteral('to');
          b.write(to);
        } else if (hasFrom) {
          b.write(from);
        } else if (hasTo) {
          b.write(to);
        }
        _writeDotField(
          b,
          'depart:',
          FlightFormat.date(pass.departAt),
          FlightFormat.time(pass.departAt),
        );
        _writeDotField(
          b,
          'arrive:',
          FlightFormat.date(pass.arriveAt),
          FlightFormat.time(pass.arriveAt),
        );
        final String terminal = pass.resolvedDepartTerminal;
        if (_hasContent(terminal)) {
          b.writeLiteral('terminal:');
          b.write(terminal);
        }
        final String gate = pass.resolvedGate;
        if (_hasContent(gate)) {
          b.writeLiteral('gate:');
          b.write(gate);
        }
        if (_hasContent(pass.seat)) {
          b.writeLiteral('seat:');
          b.write(pass.seat);
        }
        if (pass.passengers.isNotEmpty) {
          var wroteHeader = false;
          for (final p in pass.passengers) {
            if (_hasContent(p.name)) {
              if (!wroteHeader) {
                b.writeLiteral(
                  pass.passengers.length == 1 ? 'passenger:' : 'passengers:',
                );
                wroteHeader = true;
              } else {
                b.writeLiteral(',');
              }
              b.write(p.name);
            }
          }
        }
        if (_hasContent(pass.bookingRef)) {
          b.writeLiteral('pnr:');
          b.write(pass.bookingRef);
        }
    }
  }

  static void _writeDotField(
    _CompactBuilder b,
    String? label,
    String first,
    String second,
  ) {
    final bool hasA = _hasContent(first);
    final bool hasB = _hasContent(second);
    if (!hasA && !hasB) return;
    if (label != null) b.writeLiteral(label);
    if (hasA && hasB) {
      b.write(first);
      b.writeLiteral('·');
      b.write(second);
    } else if (hasA) {
      b.write(first);
    } else {
      b.write(second);
    }
  }
}

final RegExp _whitespace = RegExp(r'\s+');

List<String> _parseQueryTerms(String query) {
  final int n = query.length;
  if (n == 0) return const <String>[];
  final terms = <String>[];
  var hasNonAscii = false;
  for (var i = 0; i < n; i++) {
    if (query.codeUnitAt(i) >= 128) {
      hasNonAscii = true;
      break;
    }
  }
  if (hasNonAscii) {
    final normalized = query.trim().toLowerCase().replaceAll('-', '');
    if (normalized.isEmpty) return const <String>[];
    for (final part in normalized.split(_whitespace)) {
      if (part.isNotEmpty) terms.add(part);
    }
    return terms;
  }
  final buf = _CompactBuilder._buf;
  var len = 0;
  for (var i = 0; i < n; i++) {
    var u = query.codeUnitAt(i);
    if (u <= 32) {
      if (len > 0) {
        terms.add(String.fromCharCodes(buf, 0, len));
        len = 0;
      }
      continue;
    }
    if (u == 45) continue; // '-'
    if (u >= 65 && u <= 90) u += 32;
    if (len >= buf.length) {
      // Fallback for absurdly long query tokens
      final normalized = query.trim().toLowerCase().replaceAll('-', '');
      return normalized.isEmpty
          ? const <String>[]
          : normalized.split(_whitespace).where((s) => s.isNotEmpty).toList();
    }
    buf[len++] = u;
  }
  if (len > 0) {
    terms.add(String.fromCharCodes(buf, 0, len));
  }
  return terms;
}

List<WalletSearchEntry> searchWallet(
  List<WalletSearchEntry> entries,
  String query,
  WalletSearchScope scope,
) {
  // Every literal match is also a compact match once separators have been
  // removed from both sides. Whitespace still separates independent terms.
  final terms = _parseQueryTerms(query);
  if (terms.isEmpty) {
    if (scope == WalletSearchScope.all) {
      return List<WalletSearchEntry>.of(entries);
    }
    return <WalletSearchEntry>[
      for (final entry in entries)
        if (entry.scope == scope) entry,
    ];
  }

  final bool allScopes = scope == WalletSearchScope.all;
  final int termCount = terms.length;

  // Compute exact ASCII character mask & bigram bloom mask for the query terms.
  var qCharMask = 0;
  var qPairMask = 0;
  for (var t = 0; t < termCount; t++) {
    final term = terms[t];
    var prev = -1;
    for (var i = 0; i < term.length; i++) {
      final int u = term.codeUnitAt(i);
      qCharMask |= _CompactBuilder._charBit(u);
      if (prev >= 0) {
        qPairMask |= 1 << (((prev * 31) + u) & 51);
      }
      prev = u;
    }
  }

  // Single 1-char ASCII alphanumeric term: _charMask is exact (necessary and
  // sufficient), skipping String.contains completely.
  if (termCount == 1 && terms[0].length == 1 && qCharMask != 0) {
    final results = <WalletSearchEntry>[];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (!allScopes && entry.scope != scope) continue;
      entry._ensureIndexed();
      if ((entry._charMask & qCharMask) != 0) {
        results.add(entry);
      }
    }
    return results;
  }

  final results = <WalletSearchEntry>[];
  if (termCount == 1) {
    final String term = terms[0];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (!allScopes && entry.scope != scope) continue;
      entry._ensureIndexed();
      if ((entry._charMask & qCharMask) != qCharMask ||
          (entry._pairMask & qPairMask) != qPairMask) {
        continue;
      }
      if (entry._compactCache!.contains(term)) {
        results.add(entry);
      }
    }
    return results;
  }

  nextEntry:
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (!allScopes && entry.scope != scope) continue;
    entry._ensureIndexed();
    if ((entry._charMask & qCharMask) != qCharMask ||
        (entry._pairMask & qPairMask) != qPairMask) {
      continue;
    }
    final String compact = entry._compactCache!;
    for (var t = 0; t < termCount; t++) {
      final String term = terms[t];
      if (term.length == 1 && _CompactBuilder._charBit(term.codeUnitAt(0)) != 0) {
        // Already verified by qCharMask above.
        continue;
      }
      if (!compact.contains(term)) continue nextEntry;
    }
    results.add(entry);
  }
  return results;
}
