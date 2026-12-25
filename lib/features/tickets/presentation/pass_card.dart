import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/wallet/wallet_card_metrics.dart';
import '../application/movie_artwork_blend_provider.dart';
import '../domain/pass_catalog.dart';
import 'bus/bus_ticket_face.dart';
import 'flight/flight_ticket_face.dart';
import 'movie/movie_ticket_face.dart';
import 'open_pass.dart';
import 'pass_card_shell.dart';
import 'train/train_ticket_face.dart';
import 'wallet_movie_card.dart';

/// The glance face for [item], with the design canvas it is authored on.
///
/// Callers scale it with [WalletCardCanvas]; laid out raw it overflows anything
/// narrower than its canvas.
({Size canvas, Widget face}) passFace(
  WalletPassItem item, {
  bool useBrandColors = false,
  bool showShadow = true,
  bool artworkBlend = false,
}) => (
  canvas: item is MoviePassItem
      ? WalletCardMetrics.ticketCanvas
      : WalletCardMetrics.trainCanvas,
  face: switch (item) {
    TrainPassItem(:final ticket) => TrainTicketFace(
      ticket: ticket,
      useBrandColors: useBrandColors,
      showShadow: showShadow,
    ),
    MoviePassItem(:final pass) => MovieTicketFace(
      pass: pass,
      density: MovieTicketDensity.glance,
      useBrandColors: useBrandColors,
      artworkBlend: artworkBlend,
    ),
    BusPassItem(:final pass) => BusTicketFace(
      pass: pass,
      useBrandColors: useBrandColors,
      showShadow: showShadow,
    ),
    FlightPassItem(:final pass) => FlightTicketFace(
      pass: pass,
      useBrandColors: useBrandColors,
      showShadow: showShadow,
    ),
  },
);

/// The wallet card for one pass. Shared by both carousel modes so a card can
/// never gain a behaviour in one and not the other.
class WalletPassCard extends StatelessWidget {
  const WalletPassCard({super.key, required this.item, this.onLongPress});

  final WalletPassItem item;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => switch (item) {
    // Movies warm their detail artwork, so they keep a card of their own.
    MoviePassItem(:final pass) => Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) =>
          WalletMovieCard(
            pass: pass,
            onLongPress: onLongPress,
            artworkBlend: ref.watch(movieArtworkBlendProvider),
          ),
    ),
    _ => PassCardShell(
      face: passFace(item).face,
      detailBuilder: (_) => passDetailScreen(item),
      onLongPress: onLongPress,
    ),
  };
}
