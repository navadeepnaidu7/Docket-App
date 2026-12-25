import 'package:flutter/material.dart';

import '../domain/bus_pass_models.dart';
import 'bus/bus_pass_detail_screen.dart';
import 'bus/bus_ticket_face.dart';
import 'pass_card_shell.dart';

class WalletBusCard extends StatelessWidget {
  const WalletBusCard({super.key, required this.pass, this.onLongPress});

  final BusPass pass;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => PassCardShell(
    face: BusTicketFace(pass: pass),
    detailBuilder: (_) => BusPassDetailScreen(pass: pass),
    onLongPress: onLongPress,
  );
}
