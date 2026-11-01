import 'package:drift/drift.dart';

/// Penyimpanan pengaturan aplikasi di SQLite (Android) — bukan Hive —
/// supaya tetap tersimpan walau sistem logout / sesi berakhir / aplikasi
/// ditutup. Isinya string (JSON untuk nilai berbentuk peta).
class AppSettingsTable extends Table {
  TextColumn get settingKey => text()();
  TextColumn get settingValue => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {settingKey};
}
