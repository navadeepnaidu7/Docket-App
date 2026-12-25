import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/ids/domain/id_attachment.dart';
import '../../features/ids/domain/id_document.dart';
import 'encrypted_blob_store.dart';

const String _attachmentKeyName = 'attachment_key_v1';

/// Encrypted file store for ID document attachments.
///
/// Files live in `<app documents>/id_attachments/<docId>/<attachmentId>.enc`,
/// keyed by `attachment_key_v1`. See [EncryptedBlobStore] for the file layout
/// and the interlock that stops a new key replacing one that cannot be read.
class AttachmentStore {
  AttachmentStore({Directory? baseDir, FlutterSecureStorage? storage})
    : _blobs = EncryptedBlobStore(
        keyName: _attachmentKeyName,
        directoryName: 'id_attachments',
        baseDir: baseDir,
        storage: storage,
      );

  final EncryptedBlobStore _blobs;

  static const int _cacheCapacity = 4;

  /// LRU cache of decrypted attachment bytes, oldest first.
  ///
  /// Keyed by `<docId>/<attachmentId>` rather than the attachment id alone, so
  /// [deleteAllFor] can drop exactly one document's entries instead of flushing
  /// every other document's decrypted bytes with them.
  final Map<String, Uint8List> _lruCache = <String, Uint8List>{};
  final Map<String, Future<Uint8List>> _pendingReads =
      <String, Future<Uint8List>>{};

  static String _cacheKey(String docId, String attachmentId) =>
      '$docId/$attachmentId';

  /// Resets test-only key state.
  static void resetKeyStateForTest() =>
      EncryptedBlobStore.resetKeyStateForTest(_attachmentKeyName);

  void clearDocumentCache(String docId) {
    final prefix = '$docId/';
    _lruCache.removeWhere((key, _) => key.startsWith(prefix));
    _pendingReads.removeWhere((key, _) => key.startsWith(prefix));
  }

  void _evict(String key) {
    _lruCache.remove(key);
    _pendingReads.remove(key);
  }

  void _touchCache(String key, Uint8List bytes) {
    _lruCache.remove(key);
    _lruCache[key] = bytes;
    if (_lruCache.length > _cacheCapacity) {
      _lruCache.remove(_lruCache.keys.first);
    }
  }

  /// Encrypts and saves [file] into app storage under [docId].
  ///
  /// [file] is copied (never moved) because file picker / camera temp files
  /// reside in OS-reapable directories.
  ///
  /// [source] records provenance on the resulting record: 'picker' for a
  /// user-chosen file, 'scan' when the ID scanner hands over the original it
  /// just captured.
  Future<IdAttachment> save({
    required String docId,
    required File file,
    required IdAttachmentKind kind,
    String source = 'picker',
  }) async {
    final draft = IdAttachment(
      kind: kind,
      fileName: '',
      sizeBytes: 0,
      source: source,
    );
    final fileName = '${draft.id}.enc';
    final size = await _blobs.write(docId, fileName, file);
    return draft.copyWith(fileName: fileName, sizeBytes: size);
  }

  /// Reads and decrypts attachment bytes into memory.
  ///
  /// Results are cached in [_lruCache]. Decrypt failures surface as errors
  /// and NEVER cause disk files to be deleted.
  Future<Uint8List> resolveBytes(String docId, IdAttachment a) {
    final cacheKey = _cacheKey(docId, a.id);
    final cached = _lruCache[cacheKey];
    if (cached != null) {
      _touchCache(cacheKey, cached);
      return Future.value(cached);
    }

    // The thumbnail and hero can request the same file in one frame. Share
    // the disk read and decryption, but never retain failures or let an old
    // request repopulate the cache after a clear, removal or newer request.
    return _pendingReads.putIfAbsent(cacheKey, () {
      late final Future<Uint8List> read;
      read = _blobs
          .read(docId, a.fileName)
          .then((bytes) {
            if (identical(_pendingReads[cacheKey], read)) {
              _touchCache(cacheKey, bytes);
            }
            return bytes;
          })
          .whenComplete(() {
            if (identical(_pendingReads[cacheKey], read)) {
              _pendingReads.remove(cacheKey);
            }
          });
      return read;
    });
  }

  /// Deletes a single attachment file from disk.
  Future<void> delete(String docId, IdAttachment a) async {
    final cacheKey = _cacheKey(docId, a.id);
    // Evicted again afterwards: a read may start while the delete is queued.
    _evict(cacheKey);
    await _blobs.delete(docId, a.fileName);
    _evict(cacheKey);
  }

  /// Deletes all attachment files for a specific document ID.
  Future<void> deleteAllFor(String docId) async {
    clearDocumentCache(docId);
    await _blobs.deleteOwner(docId);
    clearDocumentCache(docId);
  }

  /// Sweeps attachment directories and removes files/folders not referenced by [live].
  Future<void> sweepOrphans(Iterable<IdDocument> live) =>
      _blobs.sweep(<String, Set<String>?>{
        for (final doc in live)
          doc.id: doc.attachments.map((att) => att.fileName).toSet(),
      });
}
