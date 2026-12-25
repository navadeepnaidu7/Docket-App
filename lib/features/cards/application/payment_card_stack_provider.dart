import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/persisted_preference.dart';

const paymentCardStackPreferenceKey = 'experimental_payment_card_stack';

final paymentCardStackProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>(
      (ref) => PersistedBoolNotifier(
        paymentCardStackPreferenceKey,
        defaultValue: false,
      ),
    );
