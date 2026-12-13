part of 'app_state.dart';

extension _PreferencesCommands on _Change {
  /// Persists a small UI preference locally and publishes it to the app.
  Future<void> saveSetting(String key, String value) async {

    await _repo.saveSetting(key, value);
    final AppData data = _current;
    _current = (data.copyWith(
      settings: <String, String>{...data.settings, key: value},
    ));
  }
}
