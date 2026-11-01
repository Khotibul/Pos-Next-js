import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/data/datasources/local/database/app_database.dart';
import 'package:posqu_mobile_lite/data/datasources/local/hive_cache.dart';
import 'package:posqu_mobile_lite/data/repositories/setting_repository_impl.dart';

/// Kontrak pengaturan aplikasi:
/// - disimpan di **SQLite** (`app_settings_table`) — sumber kebenaran,
/// - tetap tersimpan walau sistem logout (`clearAuth()` hanya sesi login),
/// - nilai lama di Hive di-migrasi lazily begitu dibaca.
void main() {
  late Directory tempDir;
  late HiveCache cache;
  late AppDatabase db;
  late SettingRepositoryImpl settings;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_logout_settings');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    cache = HiveCache();
    await cache.init();
    await cache.clearAll();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = SettingRepositoryImpl(cache: cache, database: db);
  });

  tearDown(() async {
    await db.close();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('pengaturan printer & struk tersimpan di SQLite dan bertahan setelah logout', () async {
    final config = <String, dynamic>{
      'paperSize': '80mm',
      'headerTitle': 'Toko Uji',
      'headerSubtitle': 'Cabang Pusat',
      'footerNote': 'Barang yang sudah dibeli tidak dapat ditukar',
      'printerName': 'EPSON L120 Series',
      'printerType': 'usb',
      'vendorId': 1234,
      'productId': 5678,
      'qrisImage': null, // boleh kosong — tidak boleh menggagalkan simpan
      'autoPrintAfterPayment': true,
      'showSku': false,
      'showTax': false,
      'showDiscount': true,
    };
    final saved = await settings.setPrinterConfig(config);
    expect(saved.isRight(), isTrue, reason: 'konfigurasi harus berhasil disimpan');

    // Wajib ada di SQLite (bukan hanya Hive).
    final rawSqlite = await db.appSettingsDao.getValue('printer_config');
    expect(rawSqlite, isNotNull, reason: 'konfigurasi harus tersimpan di SQLite');
    expect(jsonDecode(rawSqlite!)['paperSize'], '80mm');

    await cache.saveToken('token-xyz');
    await cache.saveUserData({'id': 'u1', 'email': 'owner@demo.local'});

    await cache.clearAuth(); // jalur logout

    expect(cache.getToken(), isNull, reason: 'sesi harus habis');
    expect(cache.getUserData(), isNull, reason: 'user sesi harus habis');

    final stored = (await settings.getPrinterConfig()).getOrElse(() => null);
    expect(stored, isNotNull,
        reason: 'pengaturan printer/struk harus tetap ada setelah logout');
    expect(stored!['paperSize'], '80mm');
    expect(stored['headerTitle'], 'Toko Uji');
    expect(stored['footerNote'], 'Barang yang sudah dibeli tidak dapat ditukar');
    expect(stored['printerName'], 'EPSON L120 Series');
    expect(stored['vendorId'], 1234);
    expect(stored['qrisImage'], isNull);
    expect(stored['autoPrintAfterPayment'], true);
    expect(stored['showSku'], false);
    expect(stored['showTax'], false);
    expect(stored['showDiscount'], true);
  });

  test('tema & URL API tersimpan di SQLite dan bertahan setelah logout', () async {
    await settings.setThemeMode('dark');
    await settings.updateApiBaseUrl('https://example.test/api');
    await cache.setCache('saved_carts', [
      {'id': 'cart-1', 'items': 3},
    ]);
    await cache.setCache('units', ['Pcs', 'Box']);
    await cache.saveRememberedCredentials('owner@demo.local', 'Password123!');
    await cache.saveToken('token-abc');

    // Ada di SQLite.
    expect(await db.appSettingsDao.getValue('theme_mode'), 'dark');
    expect(await db.appSettingsDao.getValue('API_BASE_URL'),
        'https://example.test/api');

    await cache.clearAuth(); // jalur logout

    expect((await settings.getThemeMode()).getOrElse(() => 'light'), 'dark');
    expect((await settings.getApiBaseUrl()).getOrElse(() => null),
        'https://example.test/api');
    expect(cache.getCache('saved_carts'), isNotEmpty,
        reason: 'keranjang tersimpan tidak boleh hilang');
    expect(cache.getCache('units'), ['Pcs', 'Box']);
    expect(cache.rememberPasswordEnabled, isTrue);
    expect(cache.getRememberedEmail(), 'owner@demo.local');
    expect(cache.getRememberedPassword(), 'Password123!');
  });

  test('nilai lama di Hive di-migrasi ke SQLite saat dibaca', () async {
    // Simulasi install lama: hanya ada di Hive, belum di SQLite.
    await cache.setSetting('theme_mode', 'dark');
    await cache.setSetting('API_BASE_URL', 'https://legacy.test/api');
    await cache.setSettingJson('printer_config', {'paperSize': '58mm'});
    expect(await db.appSettingsDao.getValue('theme_mode'), isNull);

    expect((await settings.getThemeMode()).getOrElse(() => 'light'), 'dark');
    expect((await settings.getApiBaseUrl()).getOrElse(() => null),
        'https://legacy.test/api');
    expect(
        (await settings.getPrinterConfig()).getOrElse(() => null)?['paperSize'],
        '58mm');

    // Setelah dibaca, sudah pindah ke SQLite (ikut tersimpan walau Hive dihapus).
    expect(await db.appSettingsDao.getValue('theme_mode'), 'dark');
    expect(await db.appSettingsDao.getValue('API_BASE_URL'),
        'https://legacy.test/api');
    expect(await db.appSettingsDao.getValue('printer_config'), isNotNull);

    await Hive.box('settings').delete('theme_mode');
    await Hive.box('settings').delete('API_BASE_URL');
    await Hive.box('settings').delete('printer_config');
    expect((await settings.getThemeMode()).getOrElse(() => 'light'), 'dark');
    expect((await settings.getApiBaseUrl()).getOrElse(() => null),
        'https://legacy.test/api');
  });

  test('getAllSettings membaca dari SQLite', () async {
    await settings.setThemeMode('dark');
    await settings.updateApiBaseUrl('https://example.test/api');

    final all = (await settings.getAllSettings()).getOrElse(() => {});
    expect(all['theme_mode'], 'dark');
    expect(all['API_BASE_URL'], 'https://example.test/api');
  });
}
