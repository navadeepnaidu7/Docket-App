import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const _kShowNavLabelsKey = 'show_nav_labels';

final showNavLabelsProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>(
      (ref) => PersistedBoolNotifier(_kShowNavLabelsKey, defaultValue: true),
    );
