import 'package:flutter/material.dart';
import '../../../core/motion/studio_page_route.dart';
import '../domain/pass_catalog.dart';
import 'bus/bus_pass_detail_screen.dart';
import 'flight/flight_pass_detail_screen.dart';
import 'movie_pass_detail_screen.dart';
import 'ticket_detail_screen.dart';

/// The detail screen for [item]. Each caller pushes it on its own route.
Widget passDetailScreen(WalletPassItem item) => switch (item) {
  TrainPassItem(:final ticket) => TicketDetailScreen(ticket: ticket),
  MoviePassItem(:final pass) => MoviePassDetailScreen(pass: pass),
  BusPassItem(:final pass) => BusPassDetailScreen(pass: pass),
  FlightPassItem(:final pass) => FlightPassDetailScreen(pass: pass),
};

Future<void> openPass(BuildContext context, WalletPassItem item) =>
    Navigator.of(
      context,
    ).push<void>(studioPageRoute<void>(builder: (_) => passDetailScreen(item)));
