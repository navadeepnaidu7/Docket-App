import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const movieArtworkBlendPreferenceKey = 'experimental_movie_artwork_blend';

/// An opt-in movie treatment; existing installs keep their current pass faces.
final movieArtworkBlendProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>(
      (ref) => PersistedBoolNotifier(
        movieArtworkBlendPreferenceKey,
        defaultValue: false,
      ),
    );
