import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const _kCardShineBorderKey = 'experimental_card_shine_border';

final cardShineBorderProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>(
      (ref) => PersistedBoolNotifier(_kCardShineBorderKey, defaultValue: false),
    );
