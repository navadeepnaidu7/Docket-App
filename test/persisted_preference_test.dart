import 'package:docket/core/haptics/haptic_service.dart';
import 'package:docket/core/haptics/haptics_provider.dart';
import 'package:docket/core/storage/persisted_preference.dart';
import 'package:docket/core/wallet/wallet_filter.dart';
import 'package:docket/features/cards/application/payment_card_stack_provider.dart';
import 'package:docket/features/dashboard/application/card_shine_border_provider.dart';
import 'package:docket/features/dashboard/application/nav_labels_provider.dart';
import 'package:docket/features/dashboard/application/pass_deck_provider.dart';
import 'package:docket/features/dashboard/application/profile_avatar_shape_provider.dart';
import 'package:docket/features/dashboard/application/search_button_provider.dart';
import 'package:docket/features/dashboard/application/wallet_filter_provider.dart';
import 'package:docket/features/tickets/application/movie_artwork_blend_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer();
  });
  tearDown(() {
    container.dispose();
    HapticService.enabled = true;
  });

  // Shipped keys and defaults: changing either loses an existing choice.
  final switches =
      <String, (StateNotifierProvider<PersistedBoolNotifier, bool>, bool)>{
        'haptics_enabled': (hapticsEnabledProvider, true),
        'show_nav_labels': (showNavLabelsProvider, true),
        'show_search_button': (searchButtonEnabledProvider, false),
        'experimental_card_shine_border': (cardShineBorderProvider, false),
        'experimental_pass_deck': (passDeckModeProvider, false),
        'experimental_wallet_filter_enabled': (
          walletFilterEnabledProvider,
          false,
        ),
        'experimental_payment_card_stack': (paymentCardStackProvider, false),
        'experimental_movie_artwork_blend': (movieArtworkBlendProvider, false),
      };

  for (final MapEntry(:key, value: (provider, fallback)) in switches.entries) {
    test('$key keeps its default, loads and stores', () async {
      expect(container.read(provider), fallback);
      await pumpEventQueue();
      expect(container.read(provider), fallback);

      SharedPreferences.setMockInitialValues({key: !fallback});
      container.invalidate(provider);
      container.read(provider);
      await pumpEventQueue();
      expect(container.read(provider), !fallback);

      await container.read(provider.notifier).toggle();
      expect(container.read(provider), fallback);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(key), fallback);
    });
  }

  test('a change made before the stored value loads wins', () async {
    SharedPreferences.setMockInitialValues({
      'show_nav_labels': true,
      'wallet_filter_category': 'card',
      'profile_avatar_shape': 'rounded',
    });
    // Each notifier is created and changed in the same synchronous step.
    container.read(showNavLabelsProvider.notifier).toggle();
    container
        .read(walletFilterCategoryProvider.notifier)
        .select(WalletFilterCategory.all);
    container.read(profileAvatarShapeProvider.notifier).toggle();
    await pumpEventQueue();

    expect(container.read(showNavLabelsProvider), isFalse);
    expect(
      container.read(walletFilterCategoryProvider),
      WalletFilterCategory.all,
    );
    expect(
      container.read(profileAvatarShapeProvider),
      ProfileAvatarShape.circle,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('show_nav_labels'), isFalse);
    expect(prefs.getString('wallet_filter_category'), 'all');
    expect(prefs.getString('profile_avatar_shape'), 'circle');
  });

  test('an automatic filter reset cannot discard an unloaded choice', () async {
    SharedPreferences.setMockInitialValues({'wallet_filter_category': 'card'});
    container.read(walletFilterCategoryProvider.notifier).resetToAll();
    await pumpEventQueue();
    expect(
      container.read(walletFilterCategoryProvider),
      WalletFilterCategory.card,
    );
  });

  test('an unknown stored name falls back to the default', () async {
    SharedPreferences.setMockInitialValues({'profile_avatar_shape': 'hexagon'});
    container.read(profileAvatarShapeProvider);
    await pumpEventQueue();
    expect(
      container.read(profileAvatarShapeProvider),
      ProfileAvatarShape.rounded,
    );
  });

  test('the haptic service follows the loaded and the chosen value', () async {
    SharedPreferences.setMockInitialValues({'haptics_enabled': false});
    container.read(hapticsEnabledProvider);
    await pumpEventQueue();
    expect(HapticService.enabled, isFalse);
    await container.read(hapticsEnabledProvider.notifier).toggle();
    expect(HapticService.enabled, isTrue);
  });

  test('disposal before the stored value arrives is harmless', () async {
    container.read(showNavLabelsProvider);
    container.invalidate(showNavLabelsProvider);
    await pumpEventQueue();
  });
}
