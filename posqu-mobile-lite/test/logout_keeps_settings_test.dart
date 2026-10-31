import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/data/datasources/local/hive_cache.dart';
import 'package:posqu_mobile_lite/data/repositories/setting_repository_impl.dart';

/// Kontrak: logout (jalur `clearAuth()`) hanya menghabiskan sesi login.
/// Pengaturan printer & struk, tema, URL API, ingat password, dan data
/// lokal dalam kotak cache (keranjang tersimpan, daftar satuan) harus tetap
/// tersimpan — pengguna tidak perlu mengatur ulang setelah keluar/masuk.
void main() {
  late Directory tempDir;
  late HiveCache cache;
  late SettingRepositoryImpl settings;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_logout_settings');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    cache = HiveCache();
    await cache.init();
    await cache.clearAll();
    settings = SettingRepositoryImpl(cache: cache);
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('pengaturan printer & struk bertahan setelah logout', () async {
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

    await cache.saveToken('token-xyz');
    await cache.saveUserData({'id': 'u1', 'email': 'owner@demo.local'});

    await cache.clearAuth(); // jalur logout

    expect(cache.getToken(), isNull, reason: 'sesi harus habis');
    expect(cache.getUserData(), isNull, reason: 'user sesi harus habis');

    expect(Hive.box('settings').get('printer_config'), isNotNull,
        reason: 'konfigurasi printer tidak boleh ikut terhapus');
    final stored = (await settings.getPrinterConfig()).getOrElse(() => null);
    expect(stored, isNotNull, reason: 'pengaturan printer/struk harus tetap ada');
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

  test('tema, URL API, keranjang tersimpan, dan ingat password bertahan setelah logout', () async {
    await settings.setThemeMode('dark');
    await settings.updateApiBaseUrl('https://example.test/api');
    await cache.setCache('saved_carts', [
      {'id': 'cart-1', 'items': 3},
    ]);
    await cache.setCache('units', ['Pcs', 'Box']);
    await cache.saveRememberedCredentials('owner@demo.local', 'Password123!');
    await cache.saveToken('token-abc');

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
}
