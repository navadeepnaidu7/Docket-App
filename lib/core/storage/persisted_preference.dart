import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A setting that starts at a default, then adopts its stored value.
///
/// A change made before the stored value arrives wins: [_load] never replaces
/// it. Writes are queued so the last change is also the last one stored.
abstract class PersistedPreferenceNotifier<T> extends StateNotifier<T> {
  PersistedPreferenceNotifier(this.key, {required T defaultValue})
    : super(defaultValue) {
    _load();
  }

  final String key;
  bool _changed = false;
  Future<void> _writes = Future<void>.value();

  /// The stored value, or null to keep the default.
  T? readFrom(SharedPreferences prefs);

  Future<void> writeTo(SharedPreferences prefs, T value);

  Future<void> _load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted || _changed) return;
    state = readFrom(prefs) ?? state;
  }

  /// Applies [value] now and completes once it is stored.
  Future<void> set(T value) {
    _changed = true;
    state = value;
    final Future<void> write = _writes.then(
      (_) async => writeTo(await SharedPreferences.getInstance(), value),
    );
    // A failed write reaches its caller but must not block later ones.
    _writes = write.catchError((Object _) {});
    return write;
  }
}

class PersistedBoolNotifier extends PersistedPreferenceNotifier<bool> {
  PersistedBoolNotifier(super.key, {required super.defaultValue});

  @override
  bool? readFrom(SharedPreferences prefs) => prefs.getBool(key);

  @override
  Future<void> writeTo(SharedPreferences prefs, bool value) =>
      prefs.setBool(key, value);

  Future<void> setEnabled(bool enabled) => set(enabled);

  Future<void> toggle() => setEnabled(!state);
}

/// Stores the enum's name. An unknown stored name keeps the default.
class PersistedEnumNotifier<T extends Enum>
    extends PersistedPreferenceNotifier<T> {
  PersistedEnumNotifier(super.key, this.values, {required super.defaultValue});

  final List<T> values;

  @override
  T? readFrom(SharedPreferences prefs) =>
      values.asNameMap()[prefs.getString(key)];

  @override
  Future<void> writeTo(SharedPreferences prefs, T value) =>
      prefs.setString(key, value.name);
}
