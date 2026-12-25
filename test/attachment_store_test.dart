import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docket/core/storage/attachment_store.dart';
import 'package:docket/core/storage/card_scan_store.dart';
import 'package:docket/features/ids/domain/id_attachment.dart';
import 'package:docket/features/ids/domain/id_document.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _storage = {};
  bool shouldThrowOnRead = false;
  bool shouldThrowOnWrite = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (shouldThrowOnRead) {
      throw Exception('KeyStore storage read failure');
    }
    return _storage[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (shouldThrowOnWrite) throw Exception('KeyStore storage write failure');
    if (value == null) {
      _storage.remove(key);
    } else {
      _storage[key] = value;
    }
  }
}

String _join(String p1, String p2, [String? p3, String? p4]) {
  final sep = Platform.pathSeparator;
  if (p4 != null) return '$p1$sep$p2$sep$p3$sep$p4';
  if (p3 != null) return '$p1$sep$p2$sep$p3';
  return '$p1$sep$p2';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late FakeSecureStorage fakeStorage;
  late AttachmentStore store;

  setUp(() async {
    AttachmentStore.resetKeyStateForTest();
    tempDir = await Directory.systemTemp.createTemp('att_store_test_');
    fakeStorage = FakeSecureStorage();
    store = AttachmentStore(baseDir: tempDir, storage: fakeStorage);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('AttachmentStore', () {
    test('save and resolveBytes round-trip returns original bytes', () async {
      final docId = 'doc_test_1';
      final sourceFile = File(_join(tempDir.path, 'source_image.jpg'));
      final originalData = Uint8List.fromList(
        List.generate(1024, (i) => (i * 7) % 256),
      );
      await sourceFile.writeAsBytes(originalData);

      final attachment = await store.save(
        docId: docId,
        file: sourceFile,
        kind: IdAttachmentKind.image,
      );

      expect(attachment.fileName, endsWith('.enc'));
      expect(attachment.kind, equals(IdAttachmentKind.image));
      expect(attachment.sizeBytes, equals(1024));

      final resolvedBytes = await store.resolveBytes(docId, attachment);
      expect(resolvedBytes, equals(originalData));
    });

    test(
      'simultaneous previews share a read, a closed session cannot refill the cache',
      () async {
        final source = await File(
          _join(tempDir.path, 'source.jpg'),
        ).writeAsBytes([1, 2, 3]);
        final attachment = await store.save(
          docId: 'doc',
          file: source,
          kind: IdAttachmentKind.image,
        );
        final hero = store.resolveBytes('doc', attachment);
        final thumb = store.resolveBytes('doc', attachment);
        expect(thumb, same(hero));
        store.clearDocumentCache('doc');
        final old = await hero;
        final fresh = await store.resolveBytes('doc', attachment);
        expect(fresh, orderedEquals(old));
        expect(fresh, isNot(same(old)));
        store.clearDocumentCache('unrelated');
        expect(await store.resolveBytes('doc', attachment), same(fresh));
        await store.delete('doc', attachment);
        await expectLater(
          store.resolveBytes('doc', attachment),
          throwsA(isA<FileSystemException>()),
        );
      },
    );

    test(
      'a failed preview can retry after the file becomes available',
      () async {
        final source = await File(
          _join(tempDir.path, 'source.jpg'),
        ).writeAsBytes([1, 2, 3]);
        final attachment = await store.save(
          docId: 'doc',
          file: source,
          kind: IdAttachmentKind.image,
        );
        final missing = attachment.copyWith(fileName: 'unavailable.enc');
        await expectLater(
          store.resolveBytes('doc', missing),
          throwsA(isA<FileSystemException>()),
        );
        expect(await store.resolveBytes('doc', attachment), [1, 2, 3]);
      },
    );

    test('delete removes attachment file from disk', () async {
      final docId = 'doc_test_2';
      final sourceFile = File(_join(tempDir.path, 'doc.pdf'));
      await sourceFile.writeAsBytes(Uint8List.fromList([1, 2, 3, 4, 5]));

      final attachment = await store.save(
        docId: docId,
        file: sourceFile,
        kind: IdAttachmentKind.pdf,
      );

      final encFile = File(
        _join(tempDir.path, 'id_attachments', docId, attachment.fileName),
      );
      expect(await encFile.exists(), isTrue);

      await store.delete(docId, attachment);
      expect(await encFile.exists(), isFalse);
    });

    test('deleteAllFor clears the document folder', () async {
      final docId = 'doc_test_3';
      final sourceFile = File(_join(tempDir.path, 'doc.jpg'));
      await sourceFile.writeAsBytes(Uint8List.fromList([10, 20, 30]));

      await store.save(
        docId: docId,
        file: sourceFile,
        kind: IdAttachmentKind.image,
      );

      final docFolder = Directory(_join(tempDir.path, 'id_attachments', docId));
      expect(await docFolder.exists(), isTrue);

      await store.deleteAllFor(docId);
      expect(await docFolder.exists(), isFalse);
    });

    test(
      'sweepOrphans deletes unreferenced file and keeps referenced file',
      () async {
        final docId1 = 'doc_live';
        final docId2 = 'doc_orphaned';

        final sourceFile = File(_join(tempDir.path, 'sample.jpg'));
        await sourceFile.writeAsBytes(Uint8List.fromList([1, 1, 1, 1]));

        final refAttachment = await store.save(
          docId: docId1,
          file: sourceFile,
          kind: IdAttachmentKind.image,
        );

        final unrefAttachment = await store.save(
          docId: docId1,
          file: sourceFile,
          kind: IdAttachmentKind.image,
        );

        await store.save(
          docId: docId2,
          file: sourceFile,
          kind: IdAttachmentKind.image,
        );

        final refFile = File(
          _join(tempDir.path, 'id_attachments', docId1, refAttachment.fileName),
        );
        final unrefFile = File(
          _join(
            tempDir.path,
            'id_attachments',
            docId1,
            unrefAttachment.fileName,
          ),
        );
        final orphanFolder = Directory(
          _join(tempDir.path, 'id_attachments', docId2),
        );

        expect(await refFile.exists(), isTrue);
        expect(await unrefFile.exists(), isTrue);
        expect(await orphanFolder.exists(), isTrue);

        final liveDoc = IdDocument(
          id: docId1,
          type: IdDocumentType.pan,
          holderName: 'Alice',
          documentNumber: 'ABCD1234',
          attachments: [refAttachment],
        );

        await store.sweepOrphans([liveDoc]);

        expect(await refFile.exists(), isTrue);
        expect(await unrefFile.exists(), isFalse);
        expect(await orphanFolder.exists(), isFalse);
      },
    );

    test(
      'interlock: throwing during key read marks key unreadable and refuses save',
      () async {
        AttachmentStore.resetKeyStateForTest();
        fakeStorage.shouldThrowOnRead = true;

        final sourceFile = File(_join(tempDir.path, 'test.jpg'));
        await sourceFile.writeAsBytes(Uint8List.fromList([1, 2, 3]));

        try {
          final result = await store.save(
            docId: 'doc_fail',
            file: sourceFile,
            kind: IdAttachmentKind.image,
          );
          fail(
            'Expected save to throw StateError, but it succeeded with attachment id ${result.id}',
          );
        } on StateError {
          // Expected StateError
        }

        fakeStorage.shouldThrowOnRead = false;

        try {
          final result = await store.save(
            docId: 'doc_fail',
            file: sourceFile,
            kind: IdAttachmentKind.image,
          );
          fail(
            'Expected save to throw StateError on second call, but it succeeded with attachment id ${result.id}',
          );
        } on StateError {
          // Expected StateError
        }
      },
    );

    test(
      'interlock: a stored key of the wrong length is refused, not replaced',
      () async {
        AttachmentStore.resetKeyStateForTest();

        // 16 bytes where 32 are required. Before the guard, this fell through
        // to the "key missing" branch and wrote a fresh key over the top,
        // which would leave every attachment already on disk undecryptable.
        const String shortKey = 'AAAAAAAAAAAAAAAAAAAAAA==';
        await fakeStorage.write(key: 'attachment_key_v1', value: shortKey);

        final sourceFile = File(_join(tempDir.path, 'short_key.jpg'));
        await sourceFile.writeAsBytes(Uint8List.fromList([9, 8, 7]));

        await expectLater(
          store.save(
            docId: 'doc_short_key',
            file: sourceFile,
            kind: IdAttachmentKind.image,
          ),
          throwsA(isA<StateError>()),
        );

        // The stored key must survive untouched: overwriting it is the
        // destructive outcome this guard exists to prevent.
        expect(await fakeStorage.read(key: 'attachment_key_v1'), shortKey);
      },
    );

    test(
      'interlock: an absent key beside existing ciphertext is refused',
      () async {
        AttachmentStore.resetKeyStateForTest();

        // No key in storage, but encrypted files are already on disk. That is
        // not a first run -- it is a restore, a cleared keystore, or a read
        // that returned null instead of throwing. Minting a key here would
        // leave the planted file undecryptable forever.
        final Directory docDir = Directory(
          _join(tempDir.path, 'id_attachments', 'doc_existing'),
        );
        await docDir.create(recursive: true);
        final File planted = File(_join(docDir.path, 'planted.enc'));
        await planted.writeAsBytes(Uint8List.fromList(List<int>.filled(64, 7)));

        final sourceFile = File(_join(tempDir.path, 'new.jpg'));
        await sourceFile.writeAsBytes(Uint8List.fromList([1, 2, 3]));

        await expectLater(
          store.save(
            docId: 'doc_existing',
            file: sourceFile,
            kind: IdAttachmentKind.image,
          ),
          throwsA(isA<StateError>()),
        );

        expect(await planted.exists(), isTrue);
        expect(await fakeStorage.read(key: 'attachment_key_v1'), isNull);
      },
    );

    test('resolveBytes never mints a key', () async {
      AttachmentStore.resetKeyStateForTest();

      // A read path that creates a key would let merely previewing a broken
      // attachment destroy every other one on the device.
      final attachment = IdAttachment(
        id: 'missing',
        kind: IdAttachmentKind.image,
        fileName: 'missing.enc',
        sizeBytes: 10,
      );

      await expectLater(
        store.resolveBytes('doc_none', attachment),
        throwsA(isA<StateError>()),
      );
      expect(await fakeStorage.read(key: 'attachment_key_v1'), isNull);
    });

    Future<IdAttachment> saveBytes(String docId, List<int> bytes) async {
      final source = File(_join(tempDir.path, 'source.bin'));
      await source.writeAsBytes(bytes);
      return store.save(
        docId: docId,
        file: source,
        kind: IdAttachmentKind.image,
      );
    }

    test('interlock: an undecodable key is refused, not replaced', () async {
      await fakeStorage.write(key: 'attachment_key_v1', value: 'not base64!');
      await expectLater(saveBytes('doc', [1]), throwsStateError);
      expect(await fakeStorage.read(key: 'attachment_key_v1'), 'not base64!');
    });

    test('interlock: a failed key write refuses later saves', () async {
      fakeStorage.shouldThrowOnWrite = true;
      await expectLater(saveBytes('doc', [1]), throwsStateError);
      fakeStorage.shouldThrowOnWrite = false;
      await expectLater(saveBytes('doc', [1]), throwsStateError);
      expect(await fakeStorage.read(key: 'attachment_key_v1'), isNull);
    });

    test('interlock: a directory that cannot be listed is populated', () async {
      // A file where the folder belongs makes listing throw.
      await File(_join(tempDir.path, 'id_attachments')).writeAsBytes([1]);
      await expectLater(saveBytes('doc', [1]), throwsStateError);
      expect(await fakeStorage.read(key: 'attachment_key_v1'), isNull);
    });

    test('interlock: a failed key read also blocks writes', () async {
      final saved = await saveBytes('doc', [1, 2, 3]);
      AttachmentStore.resetKeyStateForTest();
      fakeStorage.shouldThrowOnRead = true;
      await expectLater(store.resolveBytes('doc', saved), throwsStateError);
      fakeStorage.shouldThrowOnRead = false;
      await expectLater(saveBytes('doc', [4]), throwsStateError);
    });

    test('an unreadable attachment key leaves card scans working', () async {
      CardScanStore.resetKeyStateForTest();
      addTearDown(CardScanStore.resetKeyStateForTest);
      fakeStorage.shouldThrowOnRead = true;
      await expectLater(saveBytes('doc', [1]), throwsStateError);
      fakeStorage.shouldThrowOnRead = false;

      final cards = CardScanStore(baseDir: tempDir, storage: fakeStorage);
      final scan = await cards.save(
        cardId: 'card',
        side: 'front',
        file: File(_join(tempDir.path, 'source.bin')),
      );
      expect(await cards.read(cardId: 'card', scan: scan), [1]);
      expect(cards.keyUnreadable, isFalse);
    });

    test('a failed save does not block the ones queued behind it', () async {
      final missing = store.save(
        docId: 'doc',
        file: File(_join(tempDir.path, 'missing.jpg')),
        kind: IdAttachmentKind.image,
      );
      final next = saveBytes('doc', [5]);
      await expectLater(missing, throwsA(isA<FileSystemException>()));
      expect(await store.resolveBytes('doc', await next), [5]);
    });

    test('files are nonce, ciphertext and tag, with no temp left', () async {
      final saved = await saveBytes('doc', [1, 2, 3]);
      final folder = Directory(_join(tempDir.path, 'id_attachments', 'doc'));
      final file = await folder.list().single as File;
      expect(file.path, endsWith(saved.fileName));
      expect(await file.length(), 12 + 3 + 16);
    });

    test('decrypts a file written in the shipped layout', () async {
      // AES-256-GCM test case 14 from the GCM specification: zero key, zero
      // nonce, sixteen zero bytes.
      await fakeStorage.write(
        key: 'attachment_key_v1',
        value: base64Encode(Uint8List(32)),
      );
      final file = File(
        _join(tempDir.path, 'id_attachments', 'doc', 'known.enc'),
      );
      await file.create(recursive: true);
      const hex =
          'cea7403d4d606b6e074ec5d3baf39d18'
          'd0d1c8a799996bf0265b98b5d48ab919';
      await file.writeAsBytes([
        ...Uint8List(12),
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ]);
      final known = IdAttachment(
        id: 'known',
        kind: IdAttachmentKind.image,
        fileName: 'known.enc',
        sizeBytes: 16,
      );
      expect(await store.resolveBytes('doc', known), Uint8List(16));
    });

    test('sweep clears an interrupted write beside a live file', () async {
      final saved = await saveBytes('doc', [1, 2, 3]);
      final temp = File(
        _join(tempDir.path, 'id_attachments', 'doc', '${saved.fileName}.tmp'),
      );
      await temp.writeAsBytes([9]);
      await store.sweepOrphans([
        IdDocument(
          id: 'doc',
          type: IdDocumentType.pan,
          holderName: 'Alice',
          documentNumber: 'ABCD1234',
          attachments: [saved],
        ),
      ]);
      expect(await temp.exists(), isFalse);
      expect(await store.resolveBytes('doc', saved), [1, 2, 3]);
    });
  });
}
