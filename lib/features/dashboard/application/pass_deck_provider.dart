import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const _kPassDeckKey = 'experimental_pass_deck';

/// Swaps the Passes tab's vertical roll carousel for the horizontal stacked
/// deck. A user preference rather than a `DevFlag`, so it survives in release
/// builds. See `docs/features/pass-deck.md`.
final passDeckModeProvider = StateNotifierProvider<PersistedBoolNotifier, bool>(
  (ref) => PersistedBoolNotifier(_kPassDeckKey, defaultValue: false),
);
