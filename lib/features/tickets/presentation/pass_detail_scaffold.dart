import 'package:flutter/material.dart';

import '../../../core/haptics/haptic_service.dart';
import '../../../core/wallet/wallet_card_metrics.dart';
import '../../../shared/widgets/pill_segmented.dart';
import '../domain/pass_catalog.dart';
import '../domain/pass_code.dart';
import 'pass_code_row.dart';
import 'pass_code_screen.dart';
import 'pass_remove_flow.dart';
import 'pass_typography.dart';
import 'share/pass_share_actions.dart';

/// The fullscreen pass every category opens: title bar, face, code row, the
/// category's own content, then share.
///
/// Category terminology, copy targets and content stay with the callers.
class PassDetailScaffold extends StatefulWidget {
  const PassDetailScaffold({
    super.key,
    required this.item,
    required this.copyLabel,
    required this.copyValue,
    this.title = 'E-Ticket',
    this.face,
    this.tabs = const <(String, Widget)>[],
    this.children = const <Widget>[],
    this.sidePadding = 16,
    this.bottomPadding = 28,
  });

  final WalletPassItem item;
  final String title;
  final String copyLabel;
  final String copyValue;

  /// A face authored on [WalletCardMetrics.trainCanvas]. The movie face sizes
  /// itself and carries its own code row, so it goes in [children] instead.
  final Widget? face;

  /// Labelled views under the face, one shown at a time. Each needs its own key
  /// for the cross-fade between them.
  final List<(String, Widget)> tabs;

  /// Content under the face, and under the [tabs] when there are any.
  final List<Widget> children;
  final double sidePadding;
  final double bottomPadding;

  @override
  State<PassDetailScaffold> createState() => _PassDetailScaffoldState();
}

class _PassDetailScaffoldState extends State<PassDetailScaffold> {
  // Held here rather than beside the pill: a list row scrolled far enough away
  // is disposed, and would come back on the first tab.
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WalletPassItem item = widget.item;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: <Widget>[
                  const CloseButton(),
                  Expanded(
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      style: PassType.screenTitle(theme.colorScheme.onSurface),
                    ),
                  ),
                  PassOverflowButton(
                    item: item,
                    copyLabel: widget.copyLabel,
                    copyValue: widget.copyValue,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  widget.sidePadding,
                  4,
                  widget.sidePadding,
                  widget.bottomPadding,
                ),
                physics: const BouncingScrollPhysics(),
                children: <Widget>[
                  if (widget.face case final Widget face) ...<Widget>[
                    // The face is authored at a fixed canvas, so it needs the
                    // same scale-to-fit wrapper the wallet card uses. Dropped in
                    // raw it would overflow anything narrower than the canvas.
                    AspectRatio(
                      aspectRatio: WalletCardMetrics.trainAspect,
                      child: WalletCardCanvas(
                        designSize: WalletCardMetrics.trainCanvas,
                        child: face,
                      ),
                    ),
                    // The face draws no code, so this is the way to it. Omitted
                    // entirely when there is none: a row that opens an empty
                    // plate is worse than no row.
                    if (item.passCode case final PassCode code) ...<Widget>[
                      const SizedBox(height: 18),
                      PassCodeRow(
                        code: code,
                        onTap: () => showPassCodeScreen(context, item),
                      ),
                    ],
                  ],
                  if (widget.tabs.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 22),
                    PillSegmented<int>(
                      value: _tab,
                      segments: <(int, String)>[
                        for (int i = 0; i < widget.tabs.length; i++)
                          (i, widget.tabs[i].$1),
                      ],
                      onChanged: (int i) {
                        HapticService.select();
                        setState(() => _tab = i);
                      },
                    ),
                    const SizedBox(height: 16),
                    _TabContent(child: widget.tabs[_tab].$2),
                  ],
                  ...widget.children,
                  const SizedBox(height: 24),
                  // Last on either tab, rather than something that moves when
                  // the tab changes.
                  PassShareActions(item: item),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pill's thumb carries the motion; the content only cross-fades in place
/// while the height eases to fit. The old slide-up made both tabs drift through
/// each other.
class _TabContent extends StatelessWidget {
  const _TabContent({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 120),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[...previous, ?current],
      ),
      child: child,
    ),
  );
}
