import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const _kProfileAvatarShapeKey = 'profile_avatar_shape';

/// Shape of the top-bar mesh profile control.
enum ProfileAvatarShape {
  /// Rounded square (reference top-bar design). Default.
  rounded('Rounded'),

  /// Full circle.
  circle('Circle');

  const ProfileAvatarShape(this.label);

  final String label;
}

final profileAvatarShapeProvider =
    StateNotifierProvider<ProfileAvatarShapeNotifier, ProfileAvatarShape>(
      (Ref ref) => ProfileAvatarShapeNotifier(),
    );

class ProfileAvatarShapeNotifier
    extends PersistedEnumNotifier<ProfileAvatarShape> {
  ProfileAvatarShapeNotifier()
    : super(
        _kProfileAvatarShapeKey,
        ProfileAvatarShape.values,
        defaultValue: ProfileAvatarShape.rounded,
      );

  Future<void> setShape(ProfileAvatarShape shape) => set(shape);

  Future<void> toggle() => setShape(
    state == ProfileAvatarShape.rounded
        ? ProfileAvatarShape.circle
        : ProfileAvatarShape.rounded,
  );
}
