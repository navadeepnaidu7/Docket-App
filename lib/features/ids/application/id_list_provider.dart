import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/async/serial_queue.dart';
import '../../../core/storage/document_record_decoder.dart';
import '../../../core/storage/secure_document_store.dart';
import '../../../core/storage/secure_list_controller.dart';
import '../../../core/wallet/wallet_loading_provider.dart';
import '../domain/attachment_limits.dart';
import '../domain/id_attachment.dart';
import '../domain/id_document.dart';
import 'attachment_providers.dart';

class IdOriginalInput {
  const IdOriginalInput(this.file, {this.label = '', this.source = 'import'});
  final File file;
  final String label;
  final String source;
}

class DuplicateIdException implements Exception {
  const DuplicateIdException(this.document);
  final IdDocument document;
}

String normaliseIdNumber(String value) =>
    value.replaceAll(RegExp(r'\s|-'), '').toUpperCase();

final idListProvider =
    StateNotifierProvider<IdListController, List<IdDocument>>((ref) {
      final controller = IdListController(ref);
      controller.loaded = controller.load();
      return controller;
    });

class IdListController extends SecureListController<IdDocument> {
  IdListController(super.ref)
    : super(
        storageKey: 'saved_id_documents',
        decode: decodeIdRecords,
        encode: (IdDocument document) => document.toJson(),
        loading: idLoadingProvider,
      );

  void addDocument(IdDocument doc) =>
      edit((List<IdDocument> current) => [doc, ...current]);

  void removeDocument(String id) => edit(
    (List<IdDocument> current) =>
        current.where((IdDocument d) => d.id != id).toList(),
  );

  /// Serialises whole add operations.
  ///
  /// The limit check and the metadata append sit either side of an `await` on
  /// the encrypted write, so two adds running concurrently would both read the
  /// same pre-save list, both pass the count check, and both append -- leaving
  /// the document over its limit. That is reachable in normal use: saving a
  /// scanned ID starts an unawaited attach while the tray can start another.
  /// Running adds one at a time makes check-then-append atomic.
  final SerialQueue _attachments = SerialQueue();

  /// Commits the record and its originals before publishing completion.
  /// The same operation queue owns attachment adds, so metadata cannot race.
  Future<void> saveDocumentDurably(
    IdDocument document, {
    List<IdOriginalInput> originals = const [],
    bool isEditing = false,
  }) {
    return _attachments.run(() async {
      final staged = <IdAttachment>[];
      var commitAttempted = false;
      try {
        await settled;
        if (SecureDocumentStore.isUnreadable(storageKey)) {
          throw StateError('Stored documents could not be read.');
        }
        final number = normaliseIdNumber(document.documentNumber);
        for (final other in state) {
          if (number.isNotEmpty &&
              other.id != document.id &&
              other.type == document.type &&
              normaliseIdNumber(other.documentNumber) == number) {
            throw DuplicateIdException(other);
          }
        }
        final index = state.indexWhere((d) => d.id == document.id);
        if (isEditing && index < 0) throw StateError('This ID was removed.');
        final attachments = [
          ...(index < 0 ? document.attachments : state[index].attachments),
        ];
        final store = ref.read(attachmentStoreProvider);
        for (final input in originals) {
          final kind = kindForExtension(input.file.path);
          final size = await input.file.length();
          if (kind == null ||
              size == 0 ||
              rejectionFor(
                    existing: attachments,
                    incoming: kind,
                    sizeBytes: size,
                  ) !=
                  null) {
            throw const FormatException(
              'Unsupported file or attachment limit exceeded.',
            );
          }
          final saved = (await store.save(
            docId: document.id,
            file: input.file,
            kind: kind,
            source: input.source,
          )).copyWith(label: input.label);
          staged.add(saved);
          attachments.add(saved);
        }
        final saved = document.copyWith(attachments: attachments);
        final next = [...state];
        if (index < 0) {
          next.insert(0, saved);
        } else {
          next[index] = saved;
        }
        commitAttempted = true;
        await save(next);
        if (mounted) state = next;
      } catch (_) {
        for (final attachment in staged) {
          // A storage exception can leave commit status unknown. Keep encrypted
          // bytes until the next successful startup read reconciles ownership.
          if (commitAttempted) break;
          try {
            await ref
                .read(attachmentStoreProvider)
                .delete(document.id, attachment);
          } catch (_) {
            /* Startup orphan sweep is the backstop. */
          }
        }
        rethrow;
      }
    });
  }

  /// Adds a file attachment to an existing ID document.
  ///
  /// Enforces limits before performing file I/O to avoid orphaned files on disk.
  /// Writes encrypted bytes first, and only updates document metadata and persists
  /// after the file write completes cleanly.
  Future<AttachResult> addAttachment(
    String docId,
    File file, {
    String source = 'picker',
    String label = '',
  }) => _attachments.run(
    () => _performAttach(docId, file, source: source, label: label),
  );

  Future<AttachResult> _performAttach(
    String docId,
    File file, {
    required String source,
    required String label,
  }) async {
    await settled;
    // (a) Resolve kind from file extension
    final kind = kindForExtension(file.path);
    if (kind == null) {
      return const AttachFailure(
        AttachRejection.unsupportedType,
        'Unsupported file format.',
      );
    }

    // (b) Look up document and check limits before touching disk
    final docIndex = state.indexWhere((d) => d.id == docId);
    if (docIndex == -1) {
      return const AttachFailure(
        AttachRejection.ioError,
        'Document not found.',
      );
    }

    final doc = state[docIndex];
    final int sizeBytes;
    try {
      sizeBytes = await file.length();
    } catch (_) {
      return const AttachFailure(
        AttachRejection.ioError,
        'Unable to read attachment file.',
      );
    }

    final rejection = rejectionFor(
      existing: doc.attachments,
      incoming: kind,
      sizeBytes: sizeBytes,
    );

    if (rejection != null) {
      final String message;
      switch (rejection) {
        case AttachRejection.limitReached:
          message = 'Attachment limit reached for this file type.';
          break;
        case AttachRejection.tooLarge:
          message = 'File size exceeds maximum allowed 25 MB limit.';
          break;
        case AttachRejection.unsupportedType:
          message = 'Unsupported file format.';
          break;
        case AttachRejection.ioError:
          message = 'File access error.';
          break;
      }
      return AttachFailure(rejection, message);
    }

    // (c) Save encrypted file to disk via single shared AttachmentStore provider
    final IdAttachment savedAttachment;
    try {
      final store = ref.read(attachmentStoreProvider);
      savedAttachment = await store.save(
        docId: docId,
        file: file,
        kind: kind,
        source: source,
      );
    } catch (_) {
      return const AttachFailure(
        AttachRejection.ioError,
        'Failed to save attachment to storage.',
      );
    }

    // (d) Only after file write succeeds, update metadata row and persist
    final latestIndex = state.indexWhere((d) => d.id == docId);
    if (latestIndex == -1) {
      // The document was deleted while the encrypted write was in flight, so
      // the file just landed with no record to reference it. Drop it now
      // rather than leaving it for the startup sweep to find.
      try {
        await ref.read(attachmentStoreProvider).delete(docId, savedAttachment);
      } catch (_) {
        // Best effort; sweepOrphans is the backstop.
      }
      return const AttachFailure(
        AttachRejection.ioError,
        'Document was removed before save completed.',
      );
    }

    final latestDoc = state[latestIndex];
    final updatedDoc = latestDoc.copyWith(
      attachments: [
        ...latestDoc.attachments,
        savedAttachment.copyWith(label: label),
      ],
    );

    final next = [...state];
    next[latestIndex] = updatedDoc;
    try {
      await save(next);
      if (mounted) state = next;
      return AttachSuccess(savedAttachment.copyWith(label: label));
    } catch (_) {
      // Commit status is unknown: retain ciphertext. The gated startup sweep
      // will remove it only if a successful record read proves it unreferenced.
      return const AttachFailure(
        AttachRejection.ioError,
        'The file could not be saved. Please retry.',
      );
    }
  }

  /// Removes an attachment from an ID document.
  ///
  /// Removes the metadata row and persists first, then deletes the encrypted file.
  Future<void> removeAttachment(String docId, String attachmentId) =>
      _attachments.run(() => _removeAttachment(docId, attachmentId));

  Future<void> _removeAttachment(String docId, String attachmentId) async {
    await settled;
    final docIndex = state.indexWhere((d) => d.id == docId);
    if (docIndex == -1) return;

    final doc = state[docIndex];
    final attachmentIndex = doc.attachments.indexWhere(
      (a) => a.id == attachmentId,
    );
    if (attachmentIndex == -1) return;

    final targetAttachment = doc.attachments[attachmentIndex];
    final updatedAttachments = doc.attachments
        .where((a) => a.id != attachmentId)
        .toList();
    final updatedDoc = doc.copyWith(attachments: updatedAttachments);

    // Drop the metadata row and wait for that write to actually land before
    // touching the file. A fire-and-forget save could still be refused --
    // SecureDocumentStore rejects writes over records it could not read -- and
    // deleting first would leave a persisted row pointing at bytes that are
    // already gone, which surfaces as an undecryptable attachment next launch.
    final List<IdDocument> next = [...state];
    next[docIndex] = updatedDoc;
    // If this throws, the record still lists the attachment and the file stays
    // in place, so the row remains visible and can be retried.
    await save(next);
    if (mounted) state = next;

    try {
      final store = ref.read(attachmentStoreProvider);
      await store.delete(docId, targetAttachment);
    } catch (_) {
      // The record no longer references it, so a failed delete only leaves an
      // orphan for sweepAttachmentOrphans to collect.
    }
  }
}
