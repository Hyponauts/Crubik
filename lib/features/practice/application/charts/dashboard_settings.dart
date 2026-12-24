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
    try {
      final saved = await _store?.load();
      if (saved != null) preferences = DashboardPreferences.decode(saved);
    } on Object {
      // Bad preferences cannot prevent access to the dashboard or history.
    } finally {
      _isLoaded = true;
    }
  }

  Future<void> save() {
    final store = _store;
    if (store == null) return Future.value();
    final snapshot = preferences.encode();
    final write = _writes.then((_) => store.save(snapshot));
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  Future<void> flush() => _writes;
}
