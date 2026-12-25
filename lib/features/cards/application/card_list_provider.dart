import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/document_record_decoder.dart';
import '../../../core/storage/secure_list_controller.dart';
import '../../../core/wallet/wallet_loading_provider.dart';
import '../domain/card_number.dart';
import '../domain/payment_card.dart';

const String savedPaymentCardsKey = 'saved_payment_cards';

class DuplicateCardException implements Exception {
  const DuplicateCardException(this.card);
  final PaymentCard card;
}

final cardListProvider =
    StateNotifierProvider<CardListController, List<PaymentCard>>((ref) {
      final CardListController controller = CardListController(ref);
      controller.loaded = controller.load();
      return controller;
    });

class CardListController extends SecureListController<PaymentCard> {
  CardListController(super.ref)
    : super(
        storageKey: savedPaymentCardsKey,
        decode: decodePaymentCardRecords,
        encode: (PaymentCard card) => card.toJson(),
        loading: cardLoadingProvider,
      );

  PaymentCard? findByNumber(String raw, {String? exceptId}) {
    final String digits = cardDigits(raw);
    if (digits.isEmpty) return null;
    for (final PaymentCard card in state) {
      if (card.id == exceptId) continue;
      if (card.number == digits) return card;
    }
    return null;
  }

  /// Replaces [card] when its id is already stored, otherwise prepends it.
  ///
  /// The in-memory list is rolled back if the write is refused, so a failed
  /// save cannot leave a card on screen that the next launch will not have.
  Future<void> saveCard(PaymentCard card) async {
    await loaded;
    if (!mounted) return;
    final PaymentCard? duplicate = findByNumber(card.number, exceptId: card.id);
    if (duplicate != null) throw DuplicateCardException(duplicate);
    final int index = state.indexWhere(
      (PaymentCard item) => item.id == card.id,
    );
    final List<PaymentCard> next = <PaymentCard>[...state];
    if (index >= 0) {
      next[index] = card;
    } else {
      next.insert(0, card);
    }
    final List<PaymentCard> previous = state;
    state = next;
    try {
      await save(next);
    } catch (_) {
      if (mounted) state = previous;
      rethrow;
    }
  }

  void removeCard(String id) => edit(
    (List<PaymentCard> current) =>
        current.where((PaymentCard card) => card.id != id).toList(),
  );
}
