import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/wallet/wallet_card_metrics.dart';
import '../domain/movie_pass_models.dart';
import 'movie/movie_ticket_face.dart';
import 'movie/movie_blended_poster.dart';
import 'movie_pass_detail_screen.dart';
import 'pass_card_shell.dart';

/// Movie pass glance card — [PassCardShell] around [MovieTicketFace].
class WalletMovieCard extends StatefulWidget {
  const WalletMovieCard({
    super.key,
    required this.pass,
    this.artworkBlend = false,
    this.onLongPress,
  });

  final MoviePass pass;
  final bool artworkBlend;
  final VoidCallback? onLongPress;

  @override
  State<WalletMovieCard> createState() => _WalletMovieCardState();
}

class _WalletMovieCardState extends State<WalletMovieCard> {
  (MoviePass, Size, double, EdgeInsets)? _warmedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warmDetailArtwork();
  }

  @override
  void didUpdateWidget(covariant WalletMovieCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _warmDetailArtwork();
  }

  void _warmDetailArtwork() {
    if (!widget.artworkBlend) {
      _warmedFor = null;
      return;
    }
    final key = (
      widget.pass,
      MediaQuery.sizeOf(context),
      MediaQuery.devicePixelRatioOf(context),
      MediaQuery.paddingOf(context),
    );
    if (key == _warmedFor) return;
    _warmedFor = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _warmedFor != key) return;
      unawaited(MovieBlendedPoster.warmUp(widget.pass, context));
    });
  }

  @override
  Widget build(BuildContext context) => PassCardShell(
    face: MovieTicketFace(
      pass: widget.pass,
      density: MovieTicketDensity.glance,
      artworkBlend: widget.artworkBlend,
    ),
    detailBuilder: (_) => MoviePassDetailScreen(pass: widget.pass),
    onLongPress: widget.onLongPress,
    aspect: WalletCardMetrics.ticketAspect,
    canvas: WalletCardMetrics.ticketCanvas,
    widthFactor: 1,
  );
}
