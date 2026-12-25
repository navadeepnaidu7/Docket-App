import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/cards/domain/payment_card.dart';
import 'encrypted_blob_store.dart';

const String cardScanKeyName = 'card_scan_key_v1';

/// Encrypted front and back photos for payment cards.
///
/// Files live in `<app documents>/card_scans/<cardId>/<side>.enc`, keyed by
/// [cardScanKeyName]. See [EncryptedBlobStore] for the key interlock. Decrypted
/// card photos are deliberately not cached.
class CardScanStore {
  CardScanStore({Directory? baseDir, FlutterSecureStorage? storage})
    : _blobs = EncryptedBlobStore(
        keyName: cardScanKeyName,
        directoryName: 'card_scans',
        baseDir: baseDir,
        storage: storage,
      );

  final EncryptedBlobStore _blobs;

  bool get keyUnreadable => _blobs.keyUnreadable;

  static void resetKeyStateForTest() =>
      EncryptedBlobStore.resetKeyStateForTest(cardScanKeyName);

  /// Copies [file] into the card's folder. The source is left in place.
  Future<CardScanRef> save({
    required String cardId,
    required String side,
    required File file,
  }) async {
    final String fileName = '$side.enc';
    final int size = await _blobs.write(cardId, fileName, file);
    return CardScanRef(side: side, fileName: fileName, sizeBytes: size);
  }

  Future<Uint8List> read({required String cardId, required CardScanRef scan}) =>
      _blobs.read(cardId, scan.fileName);

  Future<void> deleteAllFor(String cardId) => _blobs.deleteOwner(cardId);

  /// Deletes folders no live or trashed card owns.
  ///
  /// The caller decides whether it is safe to call this. An empty [liveIds]
  /// set deletes every scan on disk.
  Future<void> sweepOrphans(Set<String> liveIds) =>
      _blobs.sweep(<String, Set<String>?>{for (final id in liveIds) id: null});
}
