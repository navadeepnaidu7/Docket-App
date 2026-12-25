import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/movie_artwork_blend_provider.dart';
import '../domain/movie_pass_models.dart';
import '../domain/pass_catalog.dart';
import 'pass_code_screen.dart';
import 'pass_info_card.dart';
import 'movie/movie_ticket_face.dart';
import 'movie/movie_ticket_chrome.dart';
import 'pass_detail_scaffold.dart';

/// Fullscreen e-ticket detail — shared face + booking/cinema sections.
class MoviePassDetailScreen extends ConsumerWidget {
  const MoviePassDetailScreen({super.key, required this.pass});

  final MoviePass pass;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MoviePass p = pass;
    final MoviePassItem item = MoviePassItem(p);
    return PassDetailScaffold(
      item: item,
      copyLabel: 'Copy booking ID',
      copyValue: p.bookingId,
      sidePadding: MovieTicketMetrics.detailHorizontalPadding,
      children: <Widget>[
        MovieTicketFace(
          pass: p,
          density: MovieTicketDensity.detail,
          useBrandColors: true,
          artworkBlend: ref.watch(movieArtworkBlendProvider),
          onOpenCodes: () => showPassCodeScreen(context, item),
        ),
        const SizedBox(height: 18),
        PassInfoCard(
          title: 'Booking Details',
          rows: <(String, String)>[
            ('Booking ID', p.bookingId),
            ('Order ID', p.orderId),
            ('Format', p.format),
            ('Language', p.language),
            ('Runtime', p.runtime),
            ('Certification', p.certification),
            ('Check-in', p.gateType),
          ],
        ),
        const SizedBox(height: 12),
        PassInfoCard(
          title: 'Cinema Details',
          rows: <(String, String)>[
            ('Venue', p.cinemaName),
            ('Address', p.cinemaAddress),
            ('Screen', p.screen),
          ],
        ),
      ],
    );
  }
}
