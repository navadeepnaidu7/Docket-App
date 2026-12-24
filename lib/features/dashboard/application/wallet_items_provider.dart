import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/wallet/wallet_filter.dart';
import '../../../core/wallet/wallet_items.dart';
import '../../cards/application/card_list_provider.dart';
import '../../cards/application/payment_card_stack_provider.dart';
import '../../ids/application/id_list_provider.dart';
import '../../passport/application/passport_list_provider.dart';
import 'wallet_filter_provider.dart';
import 'wallet_order_provider.dart';

// Startup and Home share the same ordered records. Neither tab changes nor
// selecting another filter should rebuild the order or walk the stores.
final orderedWalletProvider = Provider((ref) {
  final passports = ref.watch(passportListProvider);
  final idDocs = ref.watch(idListProvider);
  final cards = ref.watch(cardListProvider);
  final saved = ref.watch(walletOrderProvider);
  final order = reconcileWalletOrder(
    order: saved,
    activeIds: activeWalletItemIds(
      passports: passports,
      idDocs: idDocs,
      cards: cards,
    ),
  );
  return (
    items: sortWalletItems(
      passports: passports,
      idDocs: idDocs,
      cards: cards,
      order: order,
    ),
    // Only the dashboard may persist a repair, after all read guards pass.
    repair: listEquals(saved, order) ? null : order,
  );
});

final walletViewProvider = Provider((ref) {
  final items = ref.watch(orderedWalletProvider).items;
  final enabled = ref.watch(walletFilterEnabledProvider);
  final options = enabled
      ? walletFilterOptionsFor(items)
      : const [WalletFilterCategory.all];
  final category = enabled
      ? ref.watch(walletFilterCategoryProvider)
      : WalletFilterCategory.all;
  final resetFilter = !options.contains(category);
  final filtered = resetFilter
      ? items
      : filterWalletItems(items: items, category: category);
  return (
    options: options,
    resetFilter: resetFilter,
    filtered: filtered,
    pages: ref.watch(paymentCardStackProvider)
        ? groupWalletPaymentCards(filtered)
        : filtered,
  );
});
