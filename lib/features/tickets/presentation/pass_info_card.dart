import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/detail_info_card.dart';
import 'pass_typography.dart';

/// A titled group of label/value rows on a pass detail screen.
///
/// Rows whose value is blank are dropped rather than rendered against a dash:
/// a detail screen is a reference, and an empty row is noise on a card that is
/// already a list of facts.
class PassInfoCard extends StatelessWidget {
  const PassInfoCard({
    super.key,
    required this.title,
    required this.rows,
    this.stacked = false,
    this.valueColor,
  });

  final String title;
  final List<(String, String)> rows;

  /// Each row's label as the primary line with its value beneath, for rows
  /// that name a person rather than a field. A name in the 120dp label column
  /// wrapped, and widening the column on one card broke the shared value edge.
  final bool stacked;

  /// Colour for one row's value, or null for the ink. Keyed by the row itself
  /// because blank rows are dropped, so an index would drift.
  final Color? Function(String label, String value)? valueColor;

  @override
  Widget build(BuildContext context) {
    final List<(String, String)> shown = rows
        .where(((String, String) r) => r.$2.trim().isNotEmpty)
        .toList(growable: false);
    if (shown.isEmpty) return const SizedBox.shrink();

    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color ink = scheme.onSurface;
    final Color muted = AppTokens.secondaryLabel(scheme);
    return DetailInfoCard(
      title: title,
      children: <Widget>[
        for (final (String, String) r in shown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: stacked ? _stackedRow(r, ink, muted) : _row(r, ink, muted),
          ),
      ],
    );
  }

  Widget _row((String, String) r, Color ink, Color muted) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      SizedBox(width: 120, child: Text(r.$1, style: PassType.label(muted))),
      Expanded(
        child: Text(
          r.$2,
          style: PassType.value(valueColor?.call(r.$1, r.$2) ?? ink),
        ),
      ),
    ],
  );

  Widget _stackedRow((String, String) r, Color ink, Color muted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(r.$1, style: PassType.value(ink)),
        const SizedBox(height: 3),
        // Muted unless the row carries a status colour.
        Text(
          r.$2,
          style: PassType.label(valueColor?.call(r.$1, r.$2) ?? muted),
        ),
      ],
    );
  }
}
