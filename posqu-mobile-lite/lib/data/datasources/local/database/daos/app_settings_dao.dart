import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/app_settings_table.dart';

part 'app_settings_dao.g.dart';

/// Akses tabel pengaturan (SQLite). Sumber kebenaran pengaturan aplikasi:
/// URL API, tema, konfigurasi printer & struk, dll.
@DriftAccessor(tables: [AppSettingsTable])
class AppSettingsDao extends DatabaseAccessor<AppDatabase>
    with _$AppSettingsDaoMixin {
  AppSettingsDao(super.db);

  Future<String?> getValue(String key) async {
    final row = await (select(appSettingsTable)
          ..where((t) => t.settingKey.equals(key)))
        .getSingleOrNull();
    return row?.settingValue;
  }

  Future<void> putValue(String key, String value) async {
    await into(appSettingsTable).insertOnConflictUpdate(
      AppSettingsTableCompanion(
        settingKey: Value(key),
        settingValue: Value(value),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Untuk migrasi awal dari penyimpanan lama (banyak kunci sekaligus).
  Future<void> putAll(Map<String, String> values) async {
    if (values.isEmpty) return;
    final now = DateTime.now();
    await batch((b) {
      b.insertAllOnConflictUpdate(
        appSettingsTable,
        values.entries
            .map((e) => AppSettingsTableCompanion(
                  settingKey: Value(e.key),
                  settingValue: Value(e.value),
                  updatedAt: Value(now),
                ))
            .toList(),
      );
    });
  }

  /// Semua kunci → nilai yang tersimpan di SQLite.
  Future<Map<String, String>> getAll() async {
    final rows = await select(appSettingsTable).get();
    return {for (final r in rows) r.settingKey: r.settingValue};
  }

  /// Semua kunci yang sudah ada di SQLite (untuk deteksi migrasi per-kunci).
  Future<Set<String>> existingKeys() async {
    final rows = await select(appSettingsTable).get();
    return rows.map((r) => r.settingKey).toSet();
  }
}
