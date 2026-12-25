import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/secure_document_store.dart';
import '../../../core/storage/document_record_decoder.dart';
import '../../cards/application/card_list_provider.dart';
import '../../cards/application/card_scan_provider.dart';
import '../../cards/domain/payment_card.dart';
import '../../ids/application/attachment_providers.dart';
import '../../ids/application/id_list_provider.dart';
import '../../ids/domain/id_document.dart';
import '../../passport/application/passport_list_provider.dart';
import '../../passport/domain/passport_profile.dart';
import 'wallet_order_provider.dart';

const String trashPaymentCardsKey = 'trash_payment_cards';

class TrashState {
  final List<PassportProfile> passports;
  final List<IdDocument> idDocs;
  final List<PaymentCard> cards;

  const TrashState({
    required this.passports,
    required this.idDocs,
    this.cards = const <PaymentCard>[],
  });

  TrashState copyWith({
    List<PassportProfile>? passports,
    List<IdDocument>? idDocs,
    List<PaymentCard>? cards,
  }) {
    return TrashState(
      passports: passports ?? this.passports,
      idDocs: idDocs ?? this.idDocs,
      cards: cards ?? this.cards,
    );
  }
}

class TrashController extends StateNotifier<TrashState> {
  TrashController(this.ref)
    : super(const TrashState(passports: [], idDocs: []));

  final Ref ref;

  static const _passportsKey = 'trash_passports';
  static const _idsKey = 'trash_ids';
  static const _cardsKey = trashPaymentCardsKey;

  /// Completes when the initial read has finished. See [IdListController.loaded]
  /// -- trashed records still own their attachment files, so a sweep that ran
  /// before this settled would delete them and make restore lossy.
  late final Future<void> loaded;
  Future<void>? _loadFuture;

  /// The current trash contents, readable from outside the notifier.
  /// See [IdListController.documents] for why this exists.
  TrashState get contents => state;

  Future<void> loadTrash() => _loadFuture ??= _loadTrash();

  Future<List<String>> _readForStartup(String key) async {
    try {
      return await SecureDocumentStore.readList(key);
    } catch (_) {
      return <String>[];
    }
  }

  Future<void> _loadTrash() async {
    final lists = await Future.wait([
      _readForStartup(_passportsKey),
      _readForStartup(_idsKey),
      _readForStartup(_cardsKey),
    ]);
    if (!mounted) return;
    final (passports, ids, cards) = await (
      decodeStoredRecords(lists[0], decodePassportRecords),
      decodeStoredRecords(lists[1], decodeIdRecords),
      decodeStoredRecords(lists[2], decodePaymentCardRecords),
    ).wait;
    if (!mounted) return;
    if (passports.hasInvalidRecords) {
      SecureDocumentStore.markUnreadable(_passportsKey);
    }
    if (ids.hasInvalidRecords) SecureDocumentStore.markUnreadable(_idsKey);
    if (cards.hasInvalidRecords) SecureDocumentStore.markUnreadable(_cardsKey);
    state = TrashState(
      passports: passports.records,
      idDocs: ids.records,
      cards: cards.records,
    );
  }

  /// Stores the one list in [trash] that holds [item]'s kind.
  Future<void> _write(Object item, TrashState trash) async {
    switch (item) {
      case PassportProfile():
        await SecureDocumentStore.writeList(_passportsKey, [
          for (final PassportProfile p in trash.passports) p.toJson(),
        ]);
      case IdDocument():
        await SecureDocumentStore.writeList(_idsKey, [
          for (final IdDocument d in trash.idDocs) d.toJson(),
        ]);
      case PaymentCard():
        await SecureDocumentStore.writeList(_cardsKey, [
          for (final PaymentCard c in trash.cards) c.toJson(),
        ]);
    }
  }

  Future<void> _add(Object item) {
    state = switch (item) {
      PassportProfile() => state.copyWith(
        passports: [...state.passports, item],
      ),
      IdDocument() => state.copyWith(idDocs: [...state.idDocs, item]),
      PaymentCard() => state.copyWith(cards: [...state.cards, item]),
      _ => state,
    };
    return _write(item, state);
  }

  Future<void> _remove(Object item) {
    state = switch (item) {
      PassportProfile(:final id) => state.copyWith(
        passports: state.passports.where((p) => p.id != id).toList(),
      ),
      IdDocument(:final id) => state.copyWith(
        idDocs: state.idDocs.where((d) => d.id != id).toList(),
      ),
      PaymentCard(:final id) => state.copyWith(
        cards: state.cards.where((c) => c.id != id).toList(),
      ),
      _ => state,
    };
    return _write(item, state);
  }

  Future<void> moveToTrash(Object item) async {
    await loaded;
    if (!mounted) return;
    await _add(item);
  }

  /// Takes [item] out of the trash, then puts it back at the front of its own
  /// list and the wallet order.
  Future<void> restoreItem(Object item, WidgetRef ref) async {
    await loaded;
    if (!mounted) return;
    final String id;
    switch (item) {
      case PassportProfile():
        await _remove(item);
        ref.read(passportListProvider.notifier).addPassport(item);
        id = item.id;
      case IdDocument():
        await _remove(item);
        ref.read(idListProvider.notifier).addDocument(item);
        id = item.id;
      case PaymentCard():
        // Saving a card can be refused, so a failure puts it back in the trash.
        final TrashState previous = state;
        try {
          await _remove(item);
          await ref.read(cardListProvider.notifier).saveCard(item);
        } catch (_) {
          if (mounted) state = previous;
          try {
            await _write(item, previous);
          } catch (_) {}
          rethrow;
        }
        id = item.id;
      default:
        return;
    }
    ref.read(walletOrderProvider.notifier).updateOrderOnItemAdded(id);
  }

  Future<void> permanentlyDeleteItem(Object item) async {
    await loaded;
    if (!mounted) return;
    await _remove(item);
    // The record is gone, so a failed cleanup must not fail the deletion.
    try {
      if (item is IdDocument) {
        await ref.read(attachmentStoreProvider).deleteAllFor(item.id);
      } else if (item is PaymentCard) {
        await ref.read(cardScanStoreProvider).deleteAllFor(item.id);
      }
    } catch (_) {}
  }

  /// Deletes every trashed document for good.
  ///
  /// Deliberately a loop over [permanentlyDeleteItem], one awaited item at a
  /// time, not a second deletion path: attachment cleanup and the
  /// [SecureDocumentStore] write interlock live there. Awaiting each call also
  /// keeps the read-filter-write of one item from interleaving with the next,
  /// and a write that throws stops the loop rather than pressing on.
  Future<void> emptyTrash() async {
    await loaded;
    final List<Object> items = <Object>[
      ...state.passports,
      ...state.idDocs,
      ...state.cards,
    ];
    for (final Object item in items) {
      if (!mounted) return;
      await permanentlyDeleteItem(item);
    }
  }
}

final trashProvider = StateNotifierProvider<TrashController, TrashState>((ref) {
  final controller = TrashController(ref);
  controller.loaded = controller.loadTrash();
  return controller;
});
