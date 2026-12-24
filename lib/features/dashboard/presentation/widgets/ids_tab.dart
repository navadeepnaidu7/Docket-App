import 'dart:async';
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/wallet/wallet_backdrop_tilt.dart';
import '../../../../core/wallet/wallet_filter.dart';
import '../../../../core/wallet/wallet_layout.dart';
import '../../../../core/wallet/wallet_items.dart';
import '../../application/card_shine_border_provider.dart';
import '../../application/wallet_filter_provider.dart';
import '../../../../core/wallet/wallet_loading_provider.dart';
import '../../../../shared/widgets/rolling_card_page.dart';
import '../../../../shared/widgets/shining_action_label.dart';
import '../../../../shared/widgets/wallet_card_shine_border.dart';
import '../../../cards/domain/payment_card.dart';
import '../../../cards/presentation/card_detail_screen.dart';
import '../../../cards/presentation/payment_card_stack_view.dart';
import '../../../cards/presentation/wallet_payment_card.dart';
import '../../../ids/domain/id_document.dart';
import '../../../ids/presentation/wallet_id_card.dart';
import '../../../ids/presentation/id_document_screen.dart';
import '../../../passport/domain/passport_profile.dart';
import '../wallet_passport_card.dart';
import 'dot_indicator.dart';
import 'wallet_filter_controls.dart';
import '../../../../shared/widgets/wallet_empty_state.dart';

class IdsTab extends ConsumerStatefulWidget {
  const IdsTab({
    super.key,
    required this.items,
    required this.allItems,
    this.filterOptions,
    required this.onDeletePassport,
    required this.onDeleteId,
    this.onDeleteCard,
    required this.pageNotifier,
    this.revealItemId,
    this.backdropTilt,
    this.onAdd,
  });

  /// Visible wallet items (may be filtered).
  final List<Object> items;

  /// Full wallet list used to build filter chips.
  final List<Object> allItems;
  final List<WalletFilterCategory>? filterOptions;
  final void Function(PassportProfile) onDeletePassport;
  final void Function(IdDocument) onDeleteId;
  final void Function(PaymentCard card)? onDeleteCard;
  final VoidCallback? onAdd;
  final ValueNotifier<double> pageNotifier;

  /// Id of a card the wallet should page to, set when a Manage row is tapped.
  /// Cleared here once the request has been handled.
  final ValueNotifier<String?>? revealItemId;

  final WalletBackdropTilt? backdropTilt;

  @override
  ConsumerState<IdsTab> createState() => _IdsTabState();
}

class _IdsTabState extends ConsumerState<IdsTab> {
  late final PageController _pageCtrl;
  final ValueNotifier<int> _activePage = ValueNotifier<int>(0);
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  final ValueNotifier<String?> _stackRevealId = ValueNotifier<String?>(null);
  List<String> _lastVisibleIds = const [];
  late Map<String, int> _itemIndices;

  void _indexPages(List<String> ids) {
    _lastVisibleIds = ids;
    _itemIndices = {for (int i = 0; i < ids.length; i++) ids[i]: i};
  }

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    _pageCtrl.addListener(_onScroll);
    _indexPages(_idsFor(widget.items));
    widget.revealItemId?.addListener(_scheduleRevealJump);
    // Switching back from Manage remounts this widget, so the request that was
    // set before the mode flip arrives here as initial state, not as an event.
    _scheduleRevealJump();
  }

  @override
  void didUpdateWidget(IdsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revealItemId != widget.revealItemId) {
      oldWidget.revealItemId?.removeListener(_scheduleRevealJump);
      widget.revealItemId?.addListener(_scheduleRevealJump);
    }

    if (identical(oldWidget.items, widget.items)) return;
    final List<String> nextIds = _idsFor(widget.items);
    if (!_listEquals(_lastVisibleIds, nextIds)) {
      final int previousIndex =
          (_pageCtrl.hasClients
                  ? (_pageCtrl.page ?? 0).round()
                  : _activePage.value)
              .clamp(
                0,
                _lastVisibleIds.isEmpty ? 0 : _lastVisibleIds.length - 1,
              );
      final String? focusedId = _lastVisibleIds.isEmpty
          ? null
          : _lastVisibleIds[previousIndex];
      // A filter intentionally starts a new slice. Ordinary additions,
      // removals and reorderings should retain the document under the user.
      final bool filterChanged = _listEquals(
        _idsFor(oldWidget.allItems),
        _idsFor(widget.allItems),
      );
      final int retainedIndex = focusedId == null
          ? -1
          : nextIds.indexOf(focusedId);
      final int target = filterChanged || nextIds.isEmpty
          ? 0
          : retainedIndex >= 0
          ? retainedIndex
          : previousIndex.clamp(0, nextIds.length - 1);
      _indexPages(nextIds);
      // A pending reveal outranks the reset. Revealing clears the wallet
      // filter, which changes the visible ids in the same frame — so without
      // this the reset-to-first would fire after the reveal and quietly undo
      // it, landing on card 0 every time.
      if (widget.revealItemId?.value != null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_pageCtrl.hasClients) {
          _pageCtrl.jumpToPage(target);
        }
        _activePage.value = target;
        widget.pageNotifier.value = target.toDouble();
      });
    }
  }

  /// Pages to the requested card, then clears the request.
  ///
  /// Post-frame is load-bearing: the request is set while this widget is
  /// unmounted (Manage is on screen), so at listener time the new
  /// [PageController] has no clients and `jumpToPage` would throw.
  ///
  /// The carousel is also absent while [walletLoadingProvider] is true. Clearing
  /// the request on that frame would leave the wallet on the first document
  /// once the pages appear.
  void _scheduleRevealJump() {
    if (widget.revealItemId?.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final String? pending = widget.revealItemId?.value;
      if (pending == null) return;

      if (ref.read(walletLoadingProvider)) {
        _scheduleRevealJump();
        return;
      }
      if (!_pageCtrl.hasClients) {
        // Loaded, and there is still no page: nothing is on screen to land on.
        widget.revealItemId?.value = null;
        return;
      }

      final int index = widget.items.indexWhere(
        (Object item) =>
            walletItemId(item) == pending ||
            (item is PaymentCardStackGroup && item.containsId(pending)),
      );
      // A missing card is dropped rather than paged onto a neighbour, which
      // would look like the request worked.
      widget.revealItemId?.value = null;
      if (index < 0) return;

      _pageCtrl.jumpToPage(index);
      if (widget.items[index] is PaymentCardStackGroup) {
        _stackRevealId.value = pending;
      }
      _activePage.value = index;
      widget.pageNotifier.value = index.toDouble();
      _lastVisibleIds = _idsFor(widget.items);
    });
  }

  @override
  void dispose() {
    widget.revealItemId?.removeListener(_scheduleRevealJump);
    _pageCtrl.removeListener(_onScroll);
    _pageCtrl.dispose();
    _activePage.dispose();
    _scrolling.dispose();
    _stackRevealId.dispose();
    super.dispose();
  }

  List<String> _idsFor(List<Object> items) =>
      items.map(walletItemId).toList(growable: false);

  bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onScroll() {
    widget.pageNotifier.value = _pageCtrl.page ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final double fabClearance = WalletLayout.fabClearance(context);
    final items = widget.items;
    final bool shineEnabled = ref.watch(cardShineBorderProvider);
    final bool filterEnabled = ref.watch(walletFilterEnabledProvider);
    final WalletFilterCategory filterCategory = ref.watch(
      walletFilterCategoryProvider,
    );
    final filterOptions =
        widget.filterOptions ?? walletFilterOptionsFor(widget.allItems);
    final bool isWalletLoading = ref.watch(walletLoadingProvider);
    if (isWalletLoading) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(32, 0, 32, fabClearance),
          child: const CircularProgressIndicator.adaptive(),
        ),
      );
    }

    if (widget.allItems.isEmpty) {
      return WalletEmptyState(
        artwork: const EmptyDocsPreview(),
        lead: 'Nothing here yet.',
        prompt: 'Keep your passport, IDs, and cards ready, right here.',
        actionLabel: 'Add a document',
        onAction: widget.onAdd,
        bottomClearance: fabClearance,
      );
    }

    final WalletFilterCategory activeFilter =
        filterOptions.contains(filterCategory)
        ? filterCategory
        : WalletFilterCategory.all;
    final bool showFilterButton = filterEnabled && filterOptions.length > 1;

    return Stack(
      children: [
        items.isEmpty
            ? _FilteredEmptyState(
                message: walletFilterEmptyMessage(filterCategory),
                fabClearance: fabClearance,
                onShowAll: () {
                  ref.read(walletFilterCategoryProvider.notifier).resetToAll();
                },
              )
            : Stack(
                children: [
                  NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.depth != 0) return false;
                      if (notification is ScrollStartNotification) {
                        _scrolling.value = true;
                      } else if (notification is ScrollEndNotification) {
                        _scrolling.value = false;
                      }
                      return false;
                    },
                    child: PageView.builder(
                      controller: _pageCtrl,
                      onPageChanged: (index) => _activePage.value = index,
                      findChildIndexCallback: (key) => key is ValueKey<String>
                          ? _itemIndices[key.value]
                          : null,
                      scrollDirection: Axis.vertical,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final Widget card = switch (item) {
                          PaymentCardStackGroup group =>
                            ValueListenableBuilder<int>(
                              valueListenable: _activePage,
                              builder: (context, activePage, _) =>
                                  PaymentCardStackView(
                                    cards: group.cards,
                                    isActive: activePage == index,
                                    revealCardId: _stackRevealId,
                                    onRemove: widget.onDeleteCard,
                                    onOpen: (payment) =>
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) => CardDetailScreen(
                                              cardId: payment.id,
                                            ),
                                          ),
                                        ),
                                  ),
                            ),
                          PassportProfile profile => WalletPassportCard(
                            key: ValueKey<String>('passport-${profile.id}'),
                            profile: profile,
                            backdropTilt: widget.backdropTilt,
                            onLongPress: () => widget.onDeletePassport(profile),
                          ),
                          IdDocument document => WalletIdCard(
                            key: ValueKey<String>(
                              'id-${document.id}-${document.type.name}',
                            ),
                            document: document,
                            backdropTilt: widget.backdropTilt,
                            onLongPress: () => widget.onDeleteId(document),
                          ),
                          PaymentCard payment => AnimatedBuilder(
                            animation: Listenable.merge([
                              _activePage,
                              _scrolling,
                            ]),
                            builder: (context, _) => WalletPaymentCard(
                              key: ValueKey<String>('card-${payment.id}'),
                              card: payment,
                              animate:
                                  _activePage.value == index &&
                                  !_scrolling.value,
                              onLongPress: widget.onDeleteCard == null
                                  ? null
                                  : () => widget.onDeleteCard!(payment),
                            ),
                          ),
                          _ => const SizedBox.shrink(),
                        };

                        return RollingCardPage(
                          key: ValueKey<String>(walletItemId(item)),
                          controller: _pageCtrl,
                          index: index,
                          padding: EdgeInsets.fromLTRB(20, 8, 28, fabClearance),
                          child: item is IdDocument || item is PaymentCard
                              ? AnimatedBuilder(
                                  animation: Listenable.merge([
                                    _activePage,
                                    _scrolling,
                                  ]),
                                  builder: (context, _) {
                                    final bool isActive =
                                        !_scrolling.value &&
                                        _activePage.value == index;
                                    return Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: WalletCardShineBorder(
                                            enabled: shineEnabled,
                                            isActive: isActive,
                                            borderRadius: 24,
                                            child: card,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        _DocumentOpenAction(
                                          itemId: walletItemId(item),
                                          isActive: isActive,
                                          label: item is PaymentCard
                                              ? 'Open card'
                                              : 'Open document',
                                          onOpen: () {
                                            if (item is PaymentCard) {
                                              Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      CardDetailScreen(
                                                        cardId: item.id,
                                                      ),
                                                ),
                                              );
                                            } else if (item is IdDocument) {
                                              Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      IdDocumentScreen(
                                                        documentId: item.id,
                                                      ),
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ],
                                    );
                                  },
                                )
                              : card,
                        );
                      },
                    ),
                  ),
                  if (items.length > 1)
                    Positioned(
                      right: 12,
                      top: 0,
                      bottom: fabClearance,
                      child: Center(
                        child: AnimatedBuilder(
                          animation: _pageCtrl,
                          builder: (context, _) {
                            final double page = _pageCtrl.page ?? 0;
                            return DotIndicator(
                              count: items.length,
                              page: page,
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
        if (showFilterButton)
          Positioned(
            left: 20,
            top: 12,
            child: WalletFilterControls(
              options: filterOptions,
              selected: activeFilter,
            ),
          ),
      ],
    );
  }
}

class _DocumentOpenAction extends StatefulWidget {
  const _DocumentOpenAction({
    required this.itemId,
    required this.isActive,
    required this.label,
    required this.onOpen,
  });

  final String itemId;
  final bool isActive;
  final String label;
  final VoidCallback onOpen;

  @override
  State<_DocumentOpenAction> createState() => _DocumentOpenActionState();
}

class _DocumentOpenActionState extends State<_DocumentOpenAction> {
  Timer? _revealTimer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _scheduleReveal();
  }

  @override
  void didUpdateWidget(_DocumentOpenAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive ||
        oldWidget.itemId != widget.itemId ||
        oldWidget.label != widget.label) {
      _scheduleReveal();
    }
  }

  void _scheduleReveal() {
    _revealTimer?.cancel();
    _visible = false;
    if (!widget.isActive) return;
    _revealTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted || !widget.isActive) return;
      setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool visible = _visible && widget.isActive;
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          // Disappear in the first swipe frame; only the reveal fades.
          duration: visible && !reducedMotion
              ? const Duration(milliseconds: 700)
              : Duration.zero,
          curve: Curves.easeInOutSine,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              foregroundColor: Theme.of(context).colorScheme.onSurface,
            ),
            onPressed: visible ? widget.onOpen : null,
            child: RepaintBoundary(
              child: ShiningActionLabel(
                label: widget.label,
                enabled: visible,
                fontSize: 16,
                arrowSize: 12,
                baseOpacity: 0.62,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilteredEmptyState extends StatelessWidget {
  const _FilteredEmptyState({
    required this.message,
    required this.fabClearance,
    required this.onShowAll,
  });

  final String message;
  final double fabClearance;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color ink = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final Color muted = isDark
        ? const Color(0xFF8E8E93)
        : const Color(0xFF64748B);

    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(32, 0, 32, fabClearance),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.filter_list_off_rounded, size: 40, color: muted),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ink,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: onShowAll,
              child: const Text('Show all cards'),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyDocsPreview extends StatefulWidget {
  const EmptyDocsPreview({super.key});

  @override
  State<EmptyDocsPreview> createState() => _EmptyDocsPreviewState();
}

class _EmptyDocsPreviewState extends State<EmptyDocsPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerCtrl;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shimmerCtrl,
      builder: (context, _) {
        final double shimmerX = lerpDouble(-130, 130, _shimmerCtrl.value)!;
        return SizedBox(
          width: 220,
          height: 164,
          child: Stack(
            alignment: Alignment.center,
            children: [
              GhostDocCard(
                offset: const Offset(-18, 14),
                rotation: -0.13,
                scale: 0.90,
                color: const Color(0xFF2A9D8F),
                shimmerX: shimmerX - 28,
                alpha: 0.48,
              ),
              GhostDocCard(
                offset: const Offset(16, 4),
                rotation: 0.10,
                scale: 0.95,
                color: const Color(0xFF7C5CBF),
                shimmerX: shimmerX + 18,
                alpha: 0.56,
              ),
              GhostDocCard(
                offset: Offset.zero,
                rotation: -0.02,
                scale: 1.0,
                color: const Color(0xFF4C7CFF),
                shimmerX: shimmerX,
                alpha: 0.70,
              ),
            ],
          ),
        );
      },
    );
  }
}

class GhostDocCard extends StatelessWidget {
  const GhostDocCard({
    super.key,
    required this.offset,
    required this.rotation,
    required this.scale,
    required this.color,
    required this.shimmerX,
    required this.alpha,
  });

  final Offset offset;
  final double rotation;
  final double scale;
  final Color color;
  final double shimmerX;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: offset,
      child: Transform.rotate(
        angle: rotation,
        child: Transform.scale(
          scale: scale,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              width: 168,
              height: 108,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                color: Colors.white.withValues(alpha: 0.52),
                border: Border.all(color: Colors.white.withValues(alpha: 0.78)),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.16 * alpha),
                    blurRadius: 28,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            color.withValues(alpha: 0.16 * alpha),
                            Colors.white.withValues(alpha: 0.34),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    top: 20,
                    child: Container(
                      width: 42,
                      height: 30,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18 * alpha),
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                  ),
                  for (int i = 0; i < 3; i++)
                    Positioned(
                      left: 18,
                      right: 22 + i * 18,
                      bottom: 22 + i * 15,
                      child: Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.16 * alpha),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  Positioned(
                    left: shimmerX,
                    top: -26,
                    bottom: -26,
                    child: Transform.rotate(
                      angle: -0.45,
                      child: Container(
                        width: 34,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.38 * alpha),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
