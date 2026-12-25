import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/document_record_decoder.dart';
import '../../../core/storage/secure_list_controller.dart';
import '../../../core/wallet/wallet_loading_provider.dart';
import '../domain/passport_profile.dart';

final passportListProvider =
    StateNotifierProvider<PassportListController, List<PassportProfile>>((
      Ref ref,
    ) {
      final controller = PassportListController(ref);
      controller.loaded = controller.load();
      return controller;
    });

class PassportListController extends SecureListController<PassportProfile> {
  PassportListController(super.ref)
    : super(
        storageKey: 'saved_passports',
        decode: decodePassportRecords,
        encode: (PassportProfile profile) => profile.toJson(),
        loading: passportLoadingProvider,
      );

  /// Adds to the front so it appears immediately on the dashboard.
  void addPassport(PassportProfile profile) =>
      edit((List<PassportProfile> current) => [profile, ...current]);

  /// Removes a passport by its unique [id] — NOT by passport number,
  /// so multiple cards with the same number are never accidentally bulk-deleted.
  void removePassport(String id) => edit(
    (List<PassportProfile> current) =>
        current.where((PassportProfile p) => p.id != id).toList(),
  );
}
