import 'package:flutter/material.dart';

import '../../domain/bus_pass_models.dart';
import '../../domain/pass_catalog.dart';
import '../pass_detail_scaffold.dart';
import '../pass_info_card.dart';
import 'bus_ticket_face.dart';

/// Fullscreen bus e-ticket — the face, the boarding code, then the detail.
///
/// The face is the wallet glance card unchanged; the face never draws a code.
/// Under it, a movie-style row shows the real code on a white tile and opens
/// it fullscreen. Grouped label/value rows follow.
class BusPassDetailScreen extends StatelessWidget {
  const BusPassDetailScreen({super.key, required this.pass});

  final BusPass pass;

  @override
  Widget build(BuildContext context) {
    final String duration = busDurationLabel(pass);
    final int dayOffset = busArrivalDayOffset(pass);
    final String arrival = dayOffset > 0
        ? '${pass.arriveTime}  (+$dayOffset day${dayOffset == 1 ? '' : 's'})'
        : pass.arriveTime;

    return PassDetailScaffold(
      item: BusPassItem(pass),
      copyLabel: 'Copy booking ID',
      copyValue: pass.bookingId,
      face: BusTicketFace(pass: pass, useBrandColors: true),
      children: <Widget>[
        const SizedBox(height: 12),
        PassInfoCard(
          title: 'Journey',
          rows: <(String, String)>[
            ('Operator', pass.operator),
            ('Date', pass.date),
            ('Departure', pass.departTime),
            ('Arrival', arrival),
            ('Duration', duration),
            ('Fare', pass.fare),
          ],
        ),
        const SizedBox(height: 12),
        PassInfoCard(
          title: 'Boarding',
          rows: <(String, String)>[
            ('Boarding', pass.boardingLocation),
            ('Point', pass.boardingPoint),
            ('Platform', pass.platform),
            ('Drop', pass.dropLocation),
            ('Booking ID', pass.bookingId),
          ],
        ),
        if (pass.passengers.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          PassInfoCard(
            title: pass.passengers.length == 1 ? 'Passenger' : 'Passengers',
            stacked: true,
            rows: <(String, String)>[
              for (final BusPassenger p in pass.passengers)
                (p.name, p.seat.isEmpty ? '—' : 'Seat ${p.seat}'),
            ],
          ),
        ],
      ],
    );
  }
}
