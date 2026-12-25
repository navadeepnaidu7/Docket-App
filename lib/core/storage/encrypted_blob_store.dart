import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'secure_document_store.dart';

typedef _CipherParams = ({TransferableTypedData data, Uint8List keyBytes});

const int _nonceLength = 12;
const int _tagLength = 16;
const int _keyLength = 32;
const String _tempSuffix = '.tmp';

/// Encrypts off the UI isolate into [12-byte nonce][ciphertext][16-byte tag].
Future<TransferableTypedData> _encrypt(_CipherParams params) async {
  final SecretBox box = await AesGcm.with256bits().encrypt(
    params.data.materialize().asUint8List(),
    secretKey: SecretKey(params.keyBytes),
  );
  final int cipherEnd = _nonceLength + box.cipherText.length;
  final Uint8List out = Uint8List(cipherEnd + _tagLength)
    ..setRange(0, _nonceLength, box.nonce)
    ..setRange(_nonceLength, cipherEnd, box.cipherText)
    ..setRange(cipherEnd, cipherEnd + _tagLength, box.mac.bytes);
  return TransferableTypedData.fromList(<Uint8List>[out]);
}

/// Decrypts the layout written by [_encrypt] off the UI isolate.
Future<TransferableTypedData> _decrypt(_CipherParams params) async {
  final Uint8List raw = params.data.materialize().asUint8List();
  if (raw.length < _nonceLength + _tagLength) {
    throw const FormatException('Encrypted file is too short to decrypt.');
  }
  // Zero-copy views avoid cloning up to 25 MB of ciphertext before decrypting.
  final int cipherEnd = raw.length - _tagLength;
  final List<int> clear = await AesGcm.with256bits().decrypt(
    SecretBox(
      Uint8List.sublistView(raw, _nonceLength, cipherEnd),
      nonce: Uint8List.sublistView(raw, 0, _nonceLength),
      mac: Mac(Uint8List.sublistView(raw, cipherEnd)),
    ),
    secretKey: SecretKey(params.keyBytes),
  );
  return TransferableTypedData.fromList(<Uint8List>[
    clear is Uint8List ? clear : Uint8List.fromList(clear),
  ]);
}

String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

String _basename(String path) => path
    .replaceAll('\\', '/')
    .split('/')
    .lastWhere((String part) => part.isNotEmpty, orElse: () => '');

class _KeyState {
  bool unreadable = false;
  Uint8List? bytes;
  Future<void> queue = Future<void>.value();
}

/// AES-256-GCM files at `<app documents>/<directoryName>/<owner>/<fileName>`,
/// encrypted with the key stored in secure storage under [keyName].
///
/// A key that cannot be read, decoded or written, has the wrong length, or is
/// absent while encrypted files exist is marked unreadable, and every later
/// read and write is refused. Minting a replacement would leave those files
/// undecryptable with no way back; refusing is always recoverable.
class EncryptedBlobStore {
  EncryptedBlobStore({
    required this.keyName,
    required this.directoryName,
    Directory? baseDir,
    FlutterSecureStorage? storage,
  }) : _baseDirOverride = baseDir,
       _storage =
           storage ??
           const FlutterSecureStorage(aOptions: kDocketAndroidOptions);

  final String keyName;
  final String directoryName;
  final Directory? _baseDirOverride;
  final FlutterSecureStorage _storage;

  /// Static so separate instances over the same files share one queue and one
  /// interlock, and keyed by name so one store's bad key cannot block another.
  static final Map<String, _KeyState> _states = <String, _KeyState>{};

  static void resetKeyStateForTest(String keyName) => _states.remove(keyName);

  _KeyState get _state => _states.putIfAbsent(keyName, _KeyState.new);

  bool get keyUnreadable => _state.unreadable;

  /// Runs [operation] after every earlier mutation under this key.
  Future<T> _serialize<T>(Future<T> Function() operation) {
    final _KeyState state = _state;
    final Future<T> result = state.queue.then((_) => operation());
    state.queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Directory> _root() async {
    final Directory base =
        _baseDirOverride ?? await getApplicationDocumentsDirectory();
    return Directory(_join(base.path, directoryName)).create(recursive: true);
  }

  Future<Directory> _ownerDir(String owner) async =>
      Directory(_join((await _root()).path, owner));

  Never _refuse(String reason, {bool arm = true}) {
    if (arm) _state.unreadable = true;
    throw StateError('Refusing encrypted file operation: $keyName $reason.');
  }

  /// Returns the stored key, or null when no key exists. Never creates one.
  Future<Uint8List?> _loadKey() async {
    final _KeyState state = _state;
    if (state.unreadable) _refuse('could not be read previously');
    final Uint8List? cached = state.bytes;
    if (cached != null) return cached;

    final String? stored;
    try {
      stored = await _storage.read(key: keyName);
    } catch (_) {
      _refuse('could not be read from secure storage');
    }
    if (stored == null || stored.isEmpty) return null;

    final Uint8List decoded;
    try {
      decoded = base64Decode(stored);
    } catch (_) {
      _refuse('is corrupted');
    }
    if (decoded.length != _keyLength) _refuse('is not a 256-bit key');
    return state.bytes = decoded;
  }

  /// Key for read paths. A read must never mint a key as a side effect.
  Future<Uint8List> _requireKey() async =>
      await _loadKey() ?? _refuse('is not available', arm: false);

  Future<Uint8List> _getOrCreateKey() async {
    final Uint8List? existing = await _loadKey();
    if (existing != null) return existing;

    // A missing entry is only a first run if there is nothing to orphan. A
    // restored backup or a cleared keystore also reads as null.
    if (await _hasEncryptedFiles()) {
      _refuse('is absent but encrypted files exist');
    }

    final Random random = Random.secure();
    final Uint8List created = Uint8List.fromList(
      List<int>.generate(_keyLength, (_) => random.nextInt(256)),
    );
    try {
      await _storage.write(key: keyName, value: base64Encode(created));
    } catch (_) {
      _refuse('could not be written to secure storage');
    }
    return _state.bytes = created;
  }

  /// Interrupted writes do not count: a [_tempSuffix] file was never visible
  /// to a record, so it must not lock the store. A directory that cannot be
  /// inspected does count.
  Future<bool> _hasEncryptedFiles() async {
    try {
      final Directory root = await _root();
      return await root
          .list(recursive: true, followLinks: false)
          .any((e) => e is File && !e.path.endsWith(_tempSuffix));
    } catch (_) {
      return true;
    }
  }

  /// Encrypts a copy of [source] and returns its cleartext length.
  ///
  /// The ciphertext is flushed to a sibling temp file and renamed into place,
  /// so an interrupted write leaves any previous file intact.
  Future<int> write(String owner, String fileName, File source) =>
      _serialize(() async {
        final Uint8List keyBytes = await _getOrCreateKey();
        final Uint8List clear = await source.readAsBytes();
        final TransferableTypedData encrypted = await compute(_encrypt, (
          data: TransferableTypedData.fromList(<Uint8List>[clear]),
          keyBytes: keyBytes,
        ));

        final Directory dir = await _ownerDir(owner);
        await dir.create(recursive: true);
        final String target = _join(dir.path, fileName);
        final File temp = File('$target$_tempSuffix');
        try {
          await temp.writeAsBytes(
            encrypted.materialize().asUint8List(),
            flush: true,
          );
          await temp.rename(target);
        } catch (_) {
          try {
            await temp.delete();
          } catch (_) {
            // The sweep removes whatever is left.
          }
          rethrow;
        }
        return clear.length;
      });

  /// Decrypts a file into memory. A failure never deletes anything.
  Future<Uint8List> read(String owner, String fileName) async {
    final Uint8List keyBytes = await _requireKey();
    final File file = File(_join((await _ownerDir(owner)).path, fileName));
    if (!await file.exists()) {
      throw FileSystemException('Encrypted file is missing.', file.path);
    }
    final TransferableTypedData clear = await compute(_decrypt, (
      data: TransferableTypedData.fromList(<Uint8List>[
        await file.readAsBytes(),
      ]),
      keyBytes: keyBytes,
    ));
    return clear.materialize().asUint8List();
  }

  Future<void> delete(String owner, String fileName) => _serialize(() async {
    final File file = File(_join((await _ownerDir(owner)).path, fileName));
    if (await file.exists()) await file.delete();
  });

  Future<void> deleteOwner(String owner) => _serialize(() async {
    final Directory dir = await _ownerDir(owner);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// Deletes the folder of every owner missing from [live].
  ///
  /// Inside a live folder, interrupted writes are removed, along with any file
  /// not named in the owner's set. A null set keeps every finished file. The
  /// caller decides whether it is safe to call this at all.
  ///
  /// Names are compared by basename, not absolute path: two spellings of one
  /// path compare unequal, and the failure direction is deleting live files.
  Future<void> sweep(Map<String, Set<String>?> live) => _serialize(() async {
    for (final FileSystemEntity folder
        in await (await _root()).list().toList()) {
      if (folder is! Directory) continue;
      final String owner = _basename(folder.path);
      if (!live.containsKey(owner)) {
        await folder.delete(recursive: true);
        continue;
      }
      final Set<String>? keep = live[owner];
      for (final FileSystemEntity file in await folder.list().toList()) {
        if (file is! File) continue;
        final String name = _basename(file.path);
        if (name.endsWith(_tempSuffix) ||
            (keep != null && !keep.contains(name))) {
          await file.delete();
        }
      }
    }
  });
}
