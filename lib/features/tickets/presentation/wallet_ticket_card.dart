import 'package:flutter/material.dart';

import '../domain/ticket_models.dart';
import 'pass_card_shell.dart';
import 'ticket_detail_screen.dart';
import 'train/train_ticket_face.dart';

export '../domain/ticket_models.dart';

/// Train pass glance card.
class WalletTicketCard extends StatelessWidget {
  const WalletTicketCard({super.key, required this.ticket, this.onLongPress});

  final TrainPass ticket;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => PassCardShell(
    face: TrainTicketFace(ticket: ticket, density: TrainTicketDensity.glance),
    detailBuilder: (_) => TicketDetailScreen(ticket: ticket),
    onLongPress: onLongPress,
  );
}
