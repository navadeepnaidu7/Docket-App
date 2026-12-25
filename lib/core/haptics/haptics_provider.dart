import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/persisted_preference.dart';
import 'haptic_service.dart';

const _kHapticsEnabledKey = 'haptics_enabled';

final hapticsEnabledProvider =
    StateNotifierProvider<HapticsEnabledNotifier, bool>(
      (ref) => HapticsEnabledNotifier(),
    );

class HapticsEnabledNotifier extends PersistedBoolNotifier {
  HapticsEnabledNotifier() : super(_kHapticsEnabledKey, defaultValue: true);

  /// Mirrors every change, loaded or chosen, into [HapticService].
  @override
  set state(bool value) {
    super.state = value;
    HapticService.enabled = value;
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    await super.setEnabled(enabled);
    // Confirms turning haptics on; silent when they were just turned off.
    await HapticService.tap();
  }
}
