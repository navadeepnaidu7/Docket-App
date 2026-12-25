import 'package:flutter/material.dart';

import '../domain/flight_pass_models.dart';
import 'flight/flight_pass_detail_screen.dart';
import 'flight/flight_ticket_face.dart';
import 'pass_card_shell.dart';

class WalletFlightCard extends StatelessWidget {
  const WalletFlightCard({super.key, required this.pass, this.onLongPress});

  final FlightPass pass;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => PassCardShell(
    face: FlightTicketFace(pass: pass),
    detailBuilder: (_) => FlightPassDetailScreen(pass: pass),
    onLongPress: onLongPress,
  );
}
