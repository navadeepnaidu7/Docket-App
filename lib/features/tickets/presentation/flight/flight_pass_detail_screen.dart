import 'package:flutter/material.dart';

import '../../domain/flight_format.dart';
import '../../domain/flight_pass_models.dart';
import '../../domain/flight_trip.dart';
import '../../domain/pass_catalog.dart';
import '../pass_detail_scaffold.dart';
import '../pass_info_card.dart';
import 'flight_ticket_face.dart';
import 'flight_trip_card.dart';
import 'flight_updates_tab.dart';

/// Fullscreen boarding pass — the face, the code row, then Details | Updates.
///
/// Details is the bus and train screens' grouped rows, plus the aircraft.
/// Updates is [FlightUpdatesTab]: map, status sheet, aircraft, changes. Every
/// fact there is one the pass or the feed reported. Specs in
/// `docs/features/flight-pass.md` and `flight-pass-design.md`.
class FlightPassDetailScreen extends StatelessWidget {
  const FlightPassDetailScreen({
    super.key,
    required this.pass,
    this.clock = DateTime.now,
  });

  final FlightPass pass;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => PassDetailScaffold(
    item: FlightPassItem(pass),
    title: 'Boarding Pass',
    copyLabel: 'Copy PNR',
    copyValue: pass.bookingRef,
    face: FlightTicketFace(pass: pass, useBrandColors: true, clock: clock),
    tabs: <(String, Widget)>[
      (
        'Details',
        _DetailsTab(key: const ValueKey<String>('details'), pass: pass),
      ),
      (
        'Updates',
        FlightUpdatesTab(
          key: const ValueKey<String>('updates'),
          pass: pass,
          now: clock(),
        ),
      ),
    ],
  );
}

// ── Details ───────────────────────────────────────────────────────────────────

class _DetailsTab extends StatelessWidget {
  const _DetailsTab({super.key, required this.pass});

  final FlightPass pass;

  @override
  Widget build(BuildContext context) {
    final FlightPass p = pass;
    final int dayOffset = FlightFormat.arrivalDayOffset(p.departAt, p.arriveAt);
    final String arrival = FlightFormat.time(p.arriveAt);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (p.trip case final FlightTrip trip) ...<Widget>[
          FlightTripCard(trip: trip),
          const SizedBox(height: 12),
        ],
        PassInfoCard(
          title: 'Flight',
          rows: <(String, String)>[
            ('Airline', p.airline),
            ('Flight', p.flightNumber),
            ('Date', FlightFormat.date(p.departAt)),
            ('Duration', FlightFormat.duration(p.departAt, p.arriveAt)),
            ('Cabin', p.cabin),
          ],
        ),
        if ((p.live?.aircraft.trim().isNotEmpty ?? false) ||
            (p.live?.registration.trim().isNotEmpty ?? false)) ...<Widget>[
          const SizedBox(height: 12),
          FlightAircraftCard(pass: p, detailed: true),
        ],
        const SizedBox(height: 12),
        PassInfoCard(
          title: 'Departure',
          rows: <(String, String)>[
            ('Airport', _airportLine(p.origin)),
            ('Scheduled', FlightFormat.time(p.departAt)),
            ('Terminal', p.resolvedDepartTerminal),
            ('Gate', p.resolvedGate),
            ('Boarding', FlightFormat.time(p.boardingAt)),
          ],
        ),
        const SizedBox(height: 12),
        PassInfoCard(
          title: 'Arrival',
          rows: <(String, String)>[
            ('Airport', _airportLine(p.destination)),
            (
              'Scheduled',
              dayOffset > 0 && arrival.isNotEmpty
                  ? '$arrival  (+$dayOffset day${dayOffset == 1 ? '' : 's'})'
                  : arrival,
            ),
            ('Terminal', p.resolvedArriveTerminal),
            ('Baggage belt', p.live?.baggageBelt ?? ''),
          ],
        ),
        if (p.passengers.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          PassInfoCard(
            title: p.passengers.length == 1 ? 'Passenger' : 'Passengers',
            stacked: true,
            rows: <(String, String)>[
              for (final FlightPassenger x in p.passengers)
                (x.name, x.seat.isEmpty ? '—' : 'Seat ${x.seat}'),
            ],
          ),
        ],
        const SizedBox(height: 12),
        PassInfoCard(
          title: 'Booking',
          rows: <(String, String)>[
            ('PNR', p.bookingRef),
            ('Group', p.boardingGroup),
            ('Sequence', p.sequence),
          ],
        ),
      ],
    );
  }

  static String _airportLine(FlightAirport a) {
    final String name = a.airport.trim().isNotEmpty ? a.airport.trim() : a.city;
    return name.trim().isEmpty ? a.code : '$name (${a.code})';
  }
}
