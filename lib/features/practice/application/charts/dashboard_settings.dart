import 'dashboard_preferences.dart';

/// Stores a versioned preferences document independently of solve history.
abstract interface class DashboardSettingsStore {
  Future<String?> load();
  Future<void> save(String value);
}

class DashboardSettings {
  DashboardSettings([this._store]);

  final DashboardSettingsStore? _store;
  DashboardPreferences preferences = DashboardPreferences();
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  bool _isLoaded = false;

  bool get isLoaded => _store == null || _isLoaded;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final String? saved;
    try {
      saved = await _store?.load();
    } on Object {
      // The store might still contain valid settings. Never overwrite them.
      _loading = null;
      rethrow;
    }
    if (saved != null) {
      try {
        preferences = DashboardPreferences.decode(saved);
      } on FormatException {
        // The store was readable but the dashboard is corrupt.
      } on TypeError {
        // The root did not contain a dashboard object.
      }
    }
    _isLoaded = true;
  }

  Future<void> save() {
    final store = _store;
    if (store == null) return Future.value();
    if (!isLoaded) {
      return Future.error(
        StateError('Dashboard must be loaded before saving.'),
      );
    }
    final snapshot = preferences.encode();
    final write = _writes.then((_) => store.save(snapshot));
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  Future<void> flush() => _writes;
}
