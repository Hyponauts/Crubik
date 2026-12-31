import '../../features/practice/application/charts/dashboard_settings.dart';
import 'crubik_database.dart';

final class DriftDashboardSettingsStore implements DashboardSettingsStore {
  const DriftDashboardSettingsStore(this._database);

  static const _key = 'chart_dashboard_v1';
  final CrubikDatabase _database;

  @override
  Future<String?> load() async {
    final query = _database.select(_database.appSettings)
      ..where((setting) => setting.key.equals(_key));
    return (await query.getSingleOrNull())?.value;
  }

  @override
  Future<void> save(String value) async {
    await _database
        .into(_database.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(key: _key, value: value),
        );
  }
}
