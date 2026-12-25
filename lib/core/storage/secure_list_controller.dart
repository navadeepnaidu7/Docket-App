import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../async/serial_queue.dart';
import 'document_record_decoder.dart';
import 'secure_document_store.dart';

/// A wallet list kept in [SecureDocumentStore].
///
/// Reads once, holds back edits made before that read finishes, and writes one
/// at a time in the order the edits happened.
abstract class SecureListController<T> extends StateNotifier<List<T>> {
  SecureListController(
    this.ref, {
    required this.storageKey,
    required this.decode,
    required this.encode,
    required this.loading,
  }) : super(<T>[]);

  final Ref ref;
  final String storageKey;

  /// Top-level or static: large lists run it on another isolate.
  final ComputeCallback<List<String>, DecodedRecords<T>> decode;
  final String Function(T record) encode;
  final StateProvider<bool> loading;

  final SerialQueue _saves = SerialQueue();
  Future<void>? _loadFuture;
  bool _initialLoadComplete = false;

  /// Completes when the initial read has finished, successfully or not.
  ///
  /// Anything that reasons about "every document that exists" -- the attachment
  /// orphan sweep in particular -- has to wait on this. Acting on the empty
  /// list this controller starts with would read as "there are no documents"
  /// and delete real files.
  late final Future<void> loaded;

  /// The current records, readable from outside the notifier.
  ///
  /// `state` is protected on StateNotifier, and the orphan sweep has to read
  /// this *after* awaiting [loaded] rather than through `ref.read`, which
  /// throws if the owning widget was disposed while the load was pending.
  List<T> get documents => state;

  /// Completes once the first read and every save queued so far are done.
  @protected
  Future<void> get settled async {
    await loaded;
    await _saves.idle;
  }

  Future<void> load() =>
      _loadFuture ??= _load().whenComplete(() => _initialLoadComplete = true);

  Future<void> _load() async {
    final List<String> saved;
    try {
      saved = await SecureDocumentStore.readList(storageKey);
    } catch (_) {
      // The records exist but would not decrypt. Clear the spinner so the shell
      // is usable; the store now refuses writes for this key, so an add made in
      // this session cannot overwrite what is still on disk.
      if (mounted) ref.read(loading.notifier).state = false;
      return;
    }
    if (!mounted) return;
    final DecodedRecords<T> decoded = await decodeStoredRecords(saved, decode);
    if (!mounted) return;
    if (decoded.hasInvalidRecords) {
      SecureDocumentStore.markUnreadable(storageKey);
    }
    state = decoded.records;
    ref.read(loading.notifier).state = false;

    // Records in an older shape are rewritten once. This goes through the save
    // queue, or it could clobber a write already in flight from an add that
    // landed while we were loading.
    if (decoded.needsMigration && !decoded.hasInvalidRecords) {
      save(state).ignore();
    }
  }

  /// Completes when *this* save has landed, for callers that must not act
  /// before the record is durable.
  @protected
  Future<void> save(List<T> records) => _saves.run(
    () =>
        SecureDocumentStore.writeList(storageKey, records.map(encode).toList()),
  );

  /// Publishes [change] at once and saves it in the background. An edit made
  /// during the first read waits for it, so stored records are never dropped.
  @protected
  void edit(List<T> Function(List<T> current) change) {
    if (_loadFuture != null && !_initialLoadComplete) {
      _loadFuture!.then((_) {
        if (mounted) edit(change);
      });
      return;
    }
    final List<T> next = change(state);
    state = next;
    save(next).ignore();
  }
}
