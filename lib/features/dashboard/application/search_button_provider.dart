import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const _kSearchButtonEnabledKey = 'show_search_button';

/// Opt-in header control, like the wallet filter and pass deck: off until the
/// user adds it from Settings, so the header keeps its default shape.
final searchButtonEnabledProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>(
      (ref) =>
          PersistedBoolNotifier(_kSearchButtonEnabledKey, defaultValue: false),
    );
