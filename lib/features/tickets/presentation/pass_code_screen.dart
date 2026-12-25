import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/flight_format.dart';
import '../domain/pass_catalog.dart';
import '../domain/pass_code.dart';
import 'pass_code_view.dart';
import 'pass_typography.dart';

/// The same route and feedback for every category's scan view.
Future<void> showPassCodeScreen(BuildContext context, WalletPassItem item) {
  HapticService.tap();
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PassCodeScreen.forPass(item),
    ),
  );
}

/// The scan view: the pass's own code, or [emptyLabel] when it carries none.
class PassCodeScreen extends StatelessWidget {
  const PassCodeScreen({
    super.key,
    required this.code,
    required this.title,
    this.subtitle = '',
    this.reference = '',
    this.referenceLabel = 'Booking ID',
    this.emptyLabel = 'This ticket has no scannable code',
  });

  /// What each category prints around its code. The code is always the pass's
  /// own and may be null: never derive one from a PNR or booking reference.
  factory PassCodeScreen.forPass(WalletPassItem item) {
    final PassCode? code = item.passCode;
    return switch (item) {
      TrainPassItem(:final ticket) => PassCodeScreen(
        code: code,
        title: _join('  →  ', <String>[
          ticket.fromName.trim().isEmpty ? ticket.fromCode : ticket.fromName,
          ticket.toName.trim().isEmpty ? ticket.toCode : ticket.toName,
        ]),
        subtitle: _join(' · ', <String>[ticket.date, ticket.departTime]),
        reference: ticket.pnr,
        referenceLabel: 'PNR',
      ),
      MoviePassItem(:final pass) => PassCodeScreen(
        code: code,
        title: pass.movieTitle,
        subtitle: _join(' · ', <String>[pass.showDate, pass.showTime]),
        reference: pass.bookingId,
      ),
      BusPassItem(:final pass) => PassCodeScreen(
        code: code,
        title: _join('  →  ', <String>[
          pass.resolvedFromCity,
          pass.resolvedToCity,
        ]),
        subtitle: _join(' · ', <String>[pass.date, pass.departTime]),
        reference: pass.bookingId,
      ),
      FlightPassItem(:final pass) => PassCodeScreen(
        code: code,
        title: _join('  →  ', <String>[
          pass.origin.code,
          pass.destination.code,
        ]),
        subtitle: _join(' · ', <String>[
          pass.flightNumber,
          FlightFormat.day(pass.departAt),
          FlightFormat.time(pass.departAt),
        ]),
        reference: pass.bookingRef,
        referenceLabel: 'PNR',
      ),
    };
  }

  static String _join(String separator, List<String> parts) => parts
      .map((String part) => part.trim())
      .where((String part) => part.isNotEmpty)
      .join(separator);

  final PassCode? code;
  final String title;
  final String subtitle;
  final String reference;
  final String referenceLabel;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color ink = theme.colorScheme.onSurface;
    final Color muted = AppTokens.secondaryLabel(theme.colorScheme);

    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Align(alignment: Alignment.centerLeft, child: CloseButton()),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints bounds) {
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: bounds.maxHeight),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (title.trim().isNotEmpty)
                                  Text(
                                    title.trim(),
                                    textAlign: TextAlign.center,
                                    style: PassType.screenTitle(ink),
                                  ),
                                if (subtitle.trim().isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 6),
                                  Text(
                                    subtitle.trim(),
                                    textAlign: TextAlign.center,
                                    style: PassType.caption(muted),
                                  ),
                                ],
                                const SizedBox(height: 36),
                                LayoutBuilder(
                                  builder: (context, plateBounds) => PassCodePlate(
                                    code: code,
                                    // The white plate adds 18 dp on each side.
                                    width: math.min(
                                      260,
                                      plateBounds.maxWidth - 36,
                                    ),
                                    emptyLabel: emptyLabel,
                                  ),
                                ),
                                if (reference.trim().isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 28),
                                  Text(
                                    reference.trim(),
                                    textAlign: TextAlign.center,
                                    style: PassType.code(ink),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    referenceLabel,
                                    textAlign: TextAlign.center,
                                    style: PassType.caption(muted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
