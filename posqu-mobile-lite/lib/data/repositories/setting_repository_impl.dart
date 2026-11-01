import 'dart:convert';

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../domain/repositories/setting_repository.dart';
import '../datasources/local/database/app_database.dart';
import '../datasources/local/database/daos/app_settings_dao.dart';
import '../datasources/local/hive_cache.dart';

final settingRepositoryProvider = Provider<SettingRepository>((ref) {
  return SettingRepositoryImpl(
    cache: ref.read(hiveCacheProvider),
    database: ref.read(appDatabaseProvider),
  );
});

/// Pengaturan aplikasi disimpan di **SQLite (Drift)** — `app_settings_table` —
/// supaya tetap tersimpan walau sistem logout / sesi berakhir / aplikasi
/// ditutup. Hive box `settings` hanya dipertahankan sebagai:
/// - sumber migrasi lazily (kunci lama yang belum pernah dibaca dari SQLite)
/// - mirror tulis terbaik-untuk-pembaca langsung (mis. fallback URL API
///   di `setting_provider.dart` yang membaca Hive langsung).
class SettingRepositoryImpl implements SettingRepository {
  final HiveCache cache;
  final AppDatabase database;

  SettingRepositoryImpl({required this.cache, required this.database});

  static const String _apiKey = 'API_BASE_URL';
  static const String _printerKey = 'printer_config';
  static const String _themeKey = 'theme_mode';

  AppSettingsDao get _settings => database.appSettingsDao;

  // ---------- inti baca/tulis ----------

  /// Baca nilai string: SQLite dulu, lalu migrasi dari Hive bila belum ada.
  Future<String?> _readString(String key) async {
    try {
      final stored = await _settings.getValue(key);
      if (stored != null) return stored;
    } catch (_) {
      // SQLite tidak siap -> lanjut ke fallback Hive di bawah.
    }
    try {
      final legacy = cache.getSetting(key);
      if (legacy != null) {
        await _putSqlite(key, legacy);
        return legacy;
      }
    } catch (_) {}
    return null;
  }

  /// Tulis nilai string: SQLite (utama) + mirror Hive (terbaik).
  Future<void> _writeString(String key, String value) async {
    await _putSqlite(key, value);
    try {
      await cache.setSetting(key, value);
    } catch (_) {}
  }

  Future<void> _putSqlite(String key, String value) async {
    await _settings.putValue(key, value);
  }

  /// Baca konfigurasi JSON (printer & struk).
  Future<Map<String, dynamic>?> _readJson(String key) async {
    try {
      final stored = await _settings.getValue(key);
      if (stored != null && stored.isNotEmpty) {
        final decoded = jsonDecode(stored);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    // Kunci lama: Hive menyimpan peta langsung (bukan string).
    try {
      final legacy = cache.getSettingJson(key);
      if (legacy != null) {
        await _putSqlite(key, jsonEncode(legacy));
        return legacy;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeJson(String key, Map<String, dynamic> value) async {
    await _putSqlite(key, jsonEncode(value));
    try {
      await cache.setSettingJson(key, value);
    } catch (_) {}
  }

  // ---------- API repository ----------

  @override
  Future<Either<Failure, String?>> getSetting(String key) async {
    try {
      return Right(await _readString(key));
    } catch (e) {
      return const Right(null);
    }
  }

  @override
  Future<Either<Failure, void>> setSetting(String key, String value) async {
    try {
      await _writeString(key, value);
      return const Right(null);
    } catch (e) {
      return const Left(CacheFailure(message: 'Gagal menyimpan pengaturan'));
    }
  }

  @override
  Future<Either<Failure, Map<String, String>>> getAllSettings() async {
    try {
      final rows = await _settings.getAll();
      return Right(rows);
    } catch (e) {
      return const Left(CacheFailure(message: 'Gagal mengambil pengaturan'));
    }
  }

  @override
  Future<Either<Failure, void>> updateApiBaseUrl(String url) async {
    try {
      await _writeString(_apiKey, url.trim());
      return const Right(null);
    } catch (e) {
      return const Left(CacheFailure(message: 'Gagal mengupdate URL API'));
    }
  }

  @override
  Future<Either<Failure, String?>> getApiBaseUrl() async {
    try {
      return Right(await _readString(_apiKey));
    } catch (e) {
      return const Right(null);
    }
  }

  @override
  Future<Either<Failure, void>> setPrinterConfig(
      Map<String, dynamic> config) async {
    try {
      await _writeJson(_printerKey, config);
      return const Right(null);
    } catch (e) {
      return const Left(
          CacheFailure(message: 'Gagal menyimpan konfigurasi printer'));
    }
  }

  @override
  Future<Either<Failure, Map<String, dynamic>?>> getPrinterConfig() async {
    try {
      return Right(await _readJson(_printerKey));
    } catch (e) {
      return const Right(null);
    }
  }

  @override
  Future<Either<Failure, void>> setThemeMode(String mode) async {
    try {
      await _writeString(_themeKey, mode);
      return const Right(null);
    } catch (e) {
      return const Left(CacheFailure(message: 'Gagal menyimpan tema'));
    }
  }

  @override
  Future<Either<Failure, String>> getThemeMode() async {
    try {
      return Right(await _readString(_themeKey) ?? 'light');
    } catch (e) {
      return const Right('light');
    }
  }
}
