import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/dev/dev_flags.dart';
import '../../../core/dev/dev_flags_provider.dart';
import '../../../core/haptics/haptic_service.dart';
import '../../../core/wallet/wallet_layout.dart';
import '../../../shared/widgets/bounce_tap.dart';
import '../../../shared/widgets/rolling_card_page.dart';
import '../../../shared/widgets/stacked_card_deck.dart';
import '../../dashboard/application/pass_deck_provider.dart';
import '../../dashboard/presentation/widgets/dot_indicator.dart';
import '../application/movie_artwork_blend_provider.dart';
import '../application/pass_ingest_controller.dart';
import '../application/pass_list_provider.dart';
import '../domain/pass_catalog.dart';
import '../domain/pass_status.dart';
import 'add/add_pass_flow.dart';
import 'add/pass_ingest_morph_overlay.dart';
import 'add/pass_ingest_outcome.dart';
import 'add/pass_ingest_particle_card.dart';
import 'ghost_card_shimmer.dart';
import 'pass_card.dart';
import 'pass_remove_flow.dart';
import 'pass_sync_banner.dart';
import '../../../shared/widgets/wallet_empty_state.dart';

class TicketsTab extends ConsumerStatefulWidget {
  const TicketsTab({
    super.key,
    required this.isActive,
    this.handleFileMorphExternally = false,
  });

  final bool isActive;

  /// True when the parent dashboard hosts [PassIngestMorphOverlay] full-bleed
  /// above the bottom navigation bar.
  final bool handleFileMorphExternally;

  @override
  ConsumerState<TicketsTab> createState() => _TicketsTabState();
}

class _TicketsTabState extends ConsumerState<TicketsTab> {
  late final PageController _pageCtrl;
  final DeckController _deckCtrl = DeckController();
  String? _focusedIngestId;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    // An import may have finished while this tab was unmounted; the listener in
    // build only hears about the ones that finish from here on.
    _focusImported(ref.read(passIngestControllerProvider));
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _deckCtrl.dispose();
    super.dispose();
  }

  void _focusImported(PassIngestUiState state) {
    if (state is PassIngestSucceeded &&
        state.item.status == TicketStatus.active) {
      _focusPass(state.item.id);
    }
  }

  void _focusPass(String id) {
    if (_focusedIngestId == id) return;
    _focusedIngestId = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final List<WalletPassItem>? items = ref
          .read(activePassesProvider)
          .valueOrNull;
      if (items == null) return;
      final int index = items.indexWhere(
        (WalletPassItem item) => item.id == id,
      );
      if (index < 0) return;
      if (ref.read(passDeckModeProvider)) {
        _deckCtrl.animateToIndex(index);
      } else if (_pageCtrl.hasClients) {
        _pageCtrl.animateToPage(
          index,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Listened to, never watched: import progress belongs to [_IngestLayer], and
    // must not rebuild the passes underneath it.
    ref.listen<PassIngestUiState>(passIngestControllerProvider, (
      PassIngestUiState? previous,
      PassIngestUiState next,
    ) {
      if (next is PassIngestRunning) _focusedIngestId = null;
      if (next is PassIngestFailed) HapticService.error();
      _focusImported(next);
    });

    // Archived passes live on their own screen; this tab is active passes only.
    final AsyncValue<List<WalletPassItem>> asyncPasses = ref.watch(
      activePassesProvider,
    );

    final bool showMockBadge = ref.watch(
      devFlagsProvider.select((DevFlags flags) => flags.isMockPassesActive),
    );
    final bool deckMode = ref.watch(passDeckModeProvider);
    final double fabClearance = WalletLayout.fabClearance(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showMockBadge)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 20, 0),
            child: Text(
              'Sample passes · For exploring Docket',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const PassSyncBanner(),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              asyncPasses.when(
                loading: () => const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
                error: (Object err, StackTrace st) => _ErrorState(
                  message: 'Check your connection and try again.',
                  onRetry: () => ref.read(passListProvider.notifier).refresh(),
                ),
                data: (List<WalletPassItem> filtered) {
                  if (filtered.isEmpty) {
                    return _EmptyState(
                      isActive: widget.isActive,
                      onAdd: () => showAddPassFlow(context, ref),
                    );
                  }

                  if (deckMode) {
                    return _PassDeckView(
                      items: filtered,
                      fabClearance: fabClearance,
                      controller: _deckCtrl,
                      onRemove: (WalletPassItem item) =>
                          confirmAndRemovePass(context, ref, item),
                    );
                  }

                  return Stack(
                    children: <Widget>[
                      PageView.builder(
                        controller: _pageCtrl,
                        scrollDirection: Axis.vertical,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (BuildContext context, int index) {
                          final WalletPassItem item = filtered[index];
                          return RollingCardPage(
                            controller: _pageCtrl,
                            index: index,
                            padding: EdgeInsets.fromLTRB(
                              20,
                              0,
                              28,
                              fabClearance,
                            ),
                            child: WalletPassCard(
                              key: ValueKey<String>(item.id),
                              item: item,
                              onLongPress: () =>
                                  confirmAndRemovePass(context, ref, item),
                            ),
                          );
                        },
                      ),
                      if (filtered.length > 1)
                        Positioned(
                          right: 12,
                          top: 0,
                          bottom: fabClearance,
                          child: Center(
                            child: AnimatedBuilder(
                              animation: _pageCtrl,
                              builder: (BuildContext context, Widget? _) {
                                final double page = _pageCtrl.hasClients
                                    ? (_pageCtrl.page ?? 0)
                                    : 0;
                                return DotIndicator(
                                  count: filtered.length,
                                  page: page,
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              Positioned.fill(
                child: _IngestLayer(
                  isActive: widget.isActive,
                  handleFileMorphExternally: widget.handleFileMorphExternally,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Import progress ─────────────────────────────────────────────

/// The running, failed or finished import over the passes; nothing when idle.
class _IngestLayer extends ConsumerWidget {
  const _IngestLayer({
    required this.isActive,
    required this.handleFileMorphExternally,
  });

  final bool isActive;
  final bool handleFileMorphExternally;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PassIngestUiState state = ref.watch(passIngestControllerProvider);
    final PassIngestController controller = ref.read(
      passIngestControllerProvider.notifier,
    );
    if (state is PassIngestFailed) {
      return PassIngestOutcome(
        state: state,
        onRetry: controller.retry,
        onReplace: () => replacePassInput(context, ref),
        onDismiss: controller.dismiss,
      );
    }
    if (state.isIdle) return const SizedBox.shrink();
    if (!passIngestUsesFileMorph(state)) {
      return PassIngestParticleCard(
        state: state,
        isActive: isActive,
        onFinished: controller.finishSuccess,
      );
    }
    if (handleFileMorphExternally) return const SizedBox.shrink();
    return PassIngestMorphOverlay(
      state: state,
      isActive: isActive,
      artworkBlend: ref.watch(movieArtworkBlendProvider),
      onFinished: controller.finishSuccess,
    );
  }
}

// ── Deck mode ───────────────────────────────────────────────────

/// Passes as a horizontal deck of overlapping cards, swiped sideways.
///
/// Opt-in through Settings → Experimental. Spec in `docs/features/pass-deck.md`.
class _PassDeckView extends StatelessWidget {
  const _PassDeckView({
    required this.items,
    required this.fabClearance,
    required this.controller,
    required this.onRemove,
  });

  final List<WalletPassItem> items;
  final double fabClearance;
  final DeckController controller;
  final ValueChanged<WalletPassItem> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: StackedCardDeck(
              controller: controller,
              itemCount: items.length,
              itemBuilder: (BuildContext context, int index) {
                final WalletPassItem item = items[index];
                return WalletPassCard(
                  key: ValueKey<String>(item.id),
                  item: item,
                  onLongPress: () => onRemove(item),
                );
              },
            ),
          ),
        ),
        if (items.length > 1)
          AnimatedBuilder(
            animation: controller,
            builder: (BuildContext context, Widget? _) => DotIndicator(
              count: items.length,
              page: controller.position,
              axis: Axis.horizontal,
            ),
          ),
        // Keeps the dots clear of the floating add button rather than
        // overlapping it the way the vertical rail can afford to.
        SizedBox(height: fabClearance),
      ],
    );
  }
}

// ── Empty / error ─────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.isActive, required this.onAdd});
  final bool isActive;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return WalletEmptyState(
      // No shimmer behind another tab, whether or not the host mutes it too.
      artwork: TickerMode(enabled: isActive, child: const EmptyPassesPreview()),
      lead: 'No upcoming passes.',
      prompt: 'Add a train, bus or movie ticket to see it here.',
      actionLabel: 'Add a pass',
      onAction: onAdd,
      bottomClearance: WalletLayout.fabClearance(context),
    );
  }
}

class EmptyPassesPreview extends StatelessWidget {
  const EmptyPassesPreview({super.key});

  static final List<GhostCard> _cards = <GhostCard>[
    // Bus / Transit pass (back left)
    _card(
      offset: const Offset(-22, 10),
      rotation: -0.12,
      scale: 0.88,
      color: const Color(0xFF007AFF), // Blue transit
      shineLead: -30,
      alpha: 0.45,
      icon: Icons.arrow_forward_rounded,
    ),
    // Movie / Event pass (back right)
    _card(
      offset: const Offset(20, 4),
      rotation: 0.11,
      scale: 0.94,
      color: const Color(0xFFE50914), // Crimson movie / event
      shineLead: 22,
      alpha: 0.55,
      icon: Icons.local_activity_rounded,
    ),
    // Train / Flight boarding pass (center front)
    _card(
      offset: const Offset(0, -4),
      rotation: -0.015,
      scale: 1.0,
      color: const Color(0xFFE05638), // Warm train / rail terracotta
      shineLead: 0,
      alpha: 0.72,
      icon: Icons.flight_takeoff_rounded,
    ),
  ];

  static GhostCard _card({
    required Offset offset,
    required double rotation,
    required double scale,
    required Color color,
    required double shineLead,
    required double alpha,
    required IconData icon,
  }) => GhostCard(
    offset: offset,
    rotation: rotation,
    scale: scale,
    shineLead: shineLead,
    alpha: alpha,
    borderWidth: _GhostPassFace.border,
    clipper: const _TicketNotchClipper(notchRadius: 7, notchYFraction: 0.65),
    face: _GhostPassFace(color: color, alpha: alpha, icon: icon),
  );

  @override
  Widget build(BuildContext context) => GhostCardShimmer(
    size: const Size(220, 168),
    period: const Duration(milliseconds: 2400),
    travel: 120,
    shine: const GhostShine(
      width: 32,
      overhang: 20,
      angle: -0.42,
      opacity: 0.40,
    ),
    cards: _cards,
  );
}

class _GhostPassFace extends StatelessWidget {
  const _GhostPassFace({
    required this.color,
    required this.alpha,
    required this.icon,
  });

  final Color color;
  final double alpha;
  final IconData icon;

  static const double border = 1.2;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 146,
      height: 122,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.white.withValues(alpha: 0.54),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.82),
          width: border,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.16 * alpha),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      // The hard edge meets the outline; an antialiased one leaves a seam.
      child: ClipRect(
        clipBehavior: Clip.hardEdge,
        child: Stack(
          children: [
            // Subtle card gradient background
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.15 * alpha),
                      Colors.white.withValues(alpha: 0.38),
                    ],
                  ),
                ),
              ),
            ),

            // Header band with badge/icon
            Positioned(
              left: 14,
              top: 14,
              right: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 28,
                    height: 14,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.32 * alpha),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  Container(
                    width: 38,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.20 * alpha),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),

            // Route / title ghost bars
            Positioned(
              left: 14,
              top: 36,
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.28 * alpha),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Icon(
                      icon,
                      size: 11,
                      color: color.withValues(alpha: 0.38 * alpha),
                    ),
                  ),
                  Container(
                    width: 32,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.28 * alpha),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),

            // Perforated line above the stub
            Positioned(
              left: 10,
              right: 10,
              top: 79,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final count = (constraints.maxWidth / 6).floor();
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(
                      count,
                      (_) => Container(
                        width: 3,
                        height: 1.5,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.22 * alpha),
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // Mini barcode lines in the stub
            Positioned(
              left: 18,
              right: 18,
              bottom: 12,
              height: 18,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < 15; i++)
                    Container(
                      width: (i % 3 == 0 || i % 5 == 0) ? 2.5 : 1.2,
                      decoration: BoxDecoration(
                        color: color.withValues(
                          alpha: (0.18 + (i % 3) * 0.08) * alpha,
                        ),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A clipper that cuts ticket stub notches into the left and right edges.
class _TicketNotchClipper extends CustomClipper<Path> {
  const _TicketNotchClipper({
    required this.notchRadius,
    required this.notchYFraction,
  });

  final double notchRadius;
  final double notchYFraction;

  @override
  Path getClip(Size size) {
    final Path path = Path();
    final double r = 20.0; // corner radius
    final double ny = size.height * notchYFraction;
    final double nr = notchRadius;

    // Start top-left
    path.moveTo(r, 0);
    // Top edge
    path.lineTo(size.width - r, 0);
    path.arcToPoint(Offset(size.width, r), radius: Radius.circular(r));

    // Right edge down to notch
    path.lineTo(size.width, ny - nr);
    // Inward semi-circle notch on right
    path.arcToPoint(
      Offset(size.width, ny + nr),
      radius: Radius.circular(nr),
      clockwise: false,
    );
    path.lineTo(size.width, size.height - r);
    path.arcToPoint(
      Offset(size.width - r, size.height),
      radius: Radius.circular(r),
    );

    // Bottom edge
    path.lineTo(r, size.height);
    path.arcToPoint(Offset(0, size.height - r), radius: Radius.circular(r));

    // Left edge up to notch
    path.lineTo(0, ny + nr);
    // Inward semi-circle notch on left
    path.arcToPoint(
      Offset(0, ny - nr),
      radius: Radius.circular(nr),
      clockwise: false,
    );
    path.lineTo(0, r);
    path.arcToPoint(Offset(r, 0), radius: Radius.circular(r));

    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _TicketNotchClipper oldClipper) =>
      oldClipper.notchRadius != notchRadius ||
      oldClipper.notchYFraction != notchYFraction;
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_rounded, size: 40, color: scheme.error),
            const SizedBox(height: 12),
            Text(
              'Couldn’t load passes',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: scheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
            const SizedBox(height: 16),
            BounceTap(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Retry',
                  style: TextStyle(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
