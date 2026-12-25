import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';
import '../../../core/wallet/wallet_filter.dart';

const _kWalletFilterEnabledKey = 'experimental_wallet_filter_enabled';
const _kWalletFilterCategoryKey = 'wallet_filter_category';

final walletFilterEnabledProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>(
      (ref) =>
          PersistedBoolNotifier(_kWalletFilterEnabledKey, defaultValue: false),
    );

final walletFilterCategoryProvider =
    StateNotifierProvider<WalletFilterCategoryNotifier, WalletFilterCategory>(
      (ref) => WalletFilterCategoryNotifier(),
    );

class WalletFilterCategoryNotifier
    extends PersistedEnumNotifier<WalletFilterCategory> {
  WalletFilterCategoryNotifier()
    : super(
        _kWalletFilterCategoryKey,
        WalletFilterCategory.values,
        defaultValue: WalletFilterCategory.all,
      );

  Future<void> select(WalletFilterCategory category) => set(category);

  /// Does nothing when already on all, so an automatic reset that runs before
  /// the stored category loads cannot discard it.
  void resetToAll() {
    if (state != WalletFilterCategory.all) select(WalletFilterCategory.all);
  }
}
