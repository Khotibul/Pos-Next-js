import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:flutter_usb_printer/flutter_usb_printer.dart';

import '../../../domain/entities/sale.dart';
import '../../../core/utils/currency_formatter.dart';

/// Dilempar saat printer belum tersedia / tidak dapat dihubungi.
class PrinterNotAvailableException implements Exception {
  final String message;
  const PrinterNotAvailableException(this.message);

  @override
  String toString() => message;
}

/// Informasi perangkat printer yang terdeteksi.
class PrinterDeviceInfo {
  final String name;
  final String type; // 'bluetooth' | 'usb'
  final String? address; // MAC address (bluetooth)
  final int? vendorId; // USB
  final int? productId; // USB
  final bool bonded; // bluetooth: sudah dipasangkan (paired)

  const PrinterDeviceInfo({
    required this.name,
    required this.type,
    this.address,
    this.vendorId,
    this.productId,
    this.bonded = true,
  });

  Map<String, dynamic> toMap() => {
        'printerName': name,
        'printerType': type,
        if (address != null) 'printerAddress': address,
        if (vendorId != null) 'usbVendorId': vendorId,
        if (productId != null) 'usbProductId': productId,
      };

  static PrinterDeviceInfo? fromMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    final type =
        (map['printerType'] as String?) ?? map['type'] as String?;
    final name =
        (map['printerName'] as String?) ?? map['name'] as String?;
    if (type == null || name == null || name.isEmpty) return null;
    return PrinterDeviceInfo(
      name: name,
      type: type,
      address: (map['printerAddress'] as String?) ??
          map['address'] as String?,
      vendorId: (map['usbVendorId'] as num?)?.toInt(),
      productId: (map['usbProductId'] as num?)?.toInt(),
    );
  }
}

class PrinterDeviceService {
  PrinterDeviceService._();

  static const MethodChannel _permissionChannel =
      MethodChannel('posqu/permissions');
  static const MethodChannel _btChannel = MethodChannel('posqu/bt');
  static const MethodChannel _usbChannel = MethodChannel('posqu/usb');
  static const EventChannel _btDiscoveryChannel =
      EventChannel('posqu/btDiscovery');

  /// Encode teks menjadi byte ESC/POS yang aman.
  /// - Karakter ASCII/Latin-1 (<= 0xFF) ditulis langsung.
  /// - Tanda kutip/em-dash "pintar" (dari keyboard HP) dipetakan ke ASCII.
  /// - Karakter lain (> 0xFF, mis. emoji) diganti '?' agar tidak
  ///   menyebabkan [_enc]/[UTF8] gagal mencetak di MPOS printer.
  static List<int> _enc(String text) {
    const smart = <int, String>{
      0x2018: "'", 0x2019: "'", // ' '
      0x201C: '"', 0x201D: '"', // " "
      0x2013: '-', 0x2014: '-', // - -
      0x2026: '...', 0x00A0: ' ', // … dan NBSP
    };
    final out = <int>[];
    for (final r in text.runes) {
      if (r <= 0xFF) {
        out.add(r);
      } else {
        final sub = smart[r];
        if (sub != null) {
          out.addAll(sub.runes);
        } else {
          out.add(0x3F);
        }
      }
    }
    return out;
  }

  /// Minta izin runtime Bluetooth (Android 12+: CONNECT/SCAN,
  /// di bawahnya: lokasi). Polling hasil hingga 10 detik.
  static Future<bool> _ensurePermissions() async {
    if (!Platform.isAndroid) return true;
    try {
      final already =
          await _permissionChannel.invokeMethod('hasPrinterPermissions');
      if (already == true) return true;

      Object? res;
      try {
        res = await _permissionChannel
            .invokeMethod('requestPrinterPermissions')
            .timeout(const Duration(seconds: 90));
      } on TimeoutException {
        res = null;
      }

      if (res == true) return true;
      if (res == false) return false;

      for (var i = 0; i < 40; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        final check =
            await _permissionChannel.invokeMethod('hasPrinterPermissions');
        if (check == true) return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openPermissionSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _permissionChannel.invokeMethod('openPrinterPermissionSettings');
    } catch (_) {}
  }

  /// Izin discovery: Android 12+ cukup BLUETOOTH_SCAN (sudah diminta
  /// [_ensurePermissions]); Android <=11 framework wajibkan lokasi untuk
  /// startDiscovery — hanya diminta di versi itu.
  static Future<bool> _ensureDiscoveryPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      final has =
          await _permissionChannel.invokeMethod('hasDiscoveryPermissions');
      if (has == true) return true;

      Object? res;
      try {
        res = await _permissionChannel
            .invokeMethod('requestDiscoveryPermissions')
            .timeout(const Duration(seconds: 90));
      } on TimeoutException {
        res = null;
      }
      if (res == true) return true;
      if (res == false) return false;

      for (var i = 0; i < 40; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        final check =
            await _permissionChannel.invokeMethod('hasDiscoveryPermissions');
        if (check == true) return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Daftar perangkat bonded/paired via channel native.
  /// Plugin flutter_bluetooth_serial.getBondedDevices selalu mengecek izin
  /// lokasi (tanpa syarat versi Android) dan melempar "no_permissions" bila
  /// tidak ada — native ini tidak butuh lokasi sama sekali.
  static Future<List<PrinterDeviceInfo>> _getNativeBondedDevices() async {
    final raw = await _btChannel.invokeMethod<List<dynamic>>('getBondedDevices');
    final out = <PrinterDeviceInfo>[];
    for (final item in raw ?? const []) {
      final map = Map<String, dynamic>.from(item as Map);
      final addr = (map['address'] as String?) ?? '';
      if (addr.isEmpty) continue;
      final name = (map['name'] as String?) ?? '';
      out.add(PrinterDeviceInfo(
        name: name.isEmpty ? addr : name,
        type: 'bluetooth',
        address: addr,
        bonded: true,
      ));
    }
    return out;
  }

  /// Pindai printer yang tersedia:
  /// - Bluetooth: semua perangkat yang sudah paired/bonded.
  /// - USB/Type-C: printer yang sedang tercolok (OTG), **hanya yang berkelas
  ///   printer** — bukan semua perangkat USB.
  ///
  /// [requestPermission] = false dipakai saat pindai otomatis di latar
  /// belakang (mis. saat membuka layar Pengaturan printer) supaya aplikasi
  /// tidak langsung memunculkan dialog izin tanpa konteks.
  /// Hanya didukung di Android. Melempar [PrinterNotAvailableException]
  /// dengan pesan ramah bila izin ditolak / Bluetooth tidak aktif.
  static Future<List<PrinterDeviceInfo>> scanDevices(
      {bool requestPermission = true}) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Scan printer hanya didukung di Android');
    }

    final permitted =
        requestPermission ? await _ensurePermissions() : await _hasPermissions();
    if (!permitted && requestPermission) {
      throw const PrinterNotAvailableException(
        'Izin Bluetooth belum diberikan. '
        'Izinkan akses Bluetooth untuk aplikasi ini lalu pindai ulang.',
      );
    }

    final devices = <PrinterDeviceInfo>[];
    String? btError;

    final bt = FlutterBluetoothSerial.instance;
    var btOn = false;
    try {
      btOn = await bt.isEnabled ?? false;
    } catch (_) {
      btOn = false;
    }

    if (!btOn) {
      if (!requestPermission) {
        // Pindai otomatis di latar belakang: jangan memunculkan dialog
        // "aktifkan Bluetooth". Cukup lewati, USB tetap dipindai.
        btError = null;
      } else {
        var enabled = false;
        try {
          enabled = await bt.requestEnable() ?? false;
        } catch (_) {
          enabled = false;
        }
        if (!enabled) {
          btError =
              'Bluetooth tidak aktif. Nyalakan Bluetooth lalu pindai ulang.';
        }
      }
    }

    if (btError == null) {
      final known = <String>{};
      try {
        final bonded = await _getNativeBondedDevices();
        for (final d in bonded) {
          known.add(d.address!);
          devices.add(d);
        }
      } catch (e) {
        btError ??= 'Gagal membaca perangkat Bluetooth: $e';
      }

      // Discovery perangkat di sekitar (belum dipasangkan).
      final found = <String, PrinterDeviceInfo>{};
      StreamSubscription? sub;
      final finished = Completer<void>();
      try {
        sub = _btDiscoveryChannel.receiveBroadcastStream().listen((event) {
          final map = Map<String, dynamic>.from(event as Map);
          if (map['event'] == 'finished') {
            if (!finished.isCompleted) finished.complete();
            return;
          }
          final addr = (map['address'] as String?) ?? '';
          if (addr.isEmpty || known.contains(addr) || found.containsKey(addr)) {
            return;
          }
          final name = (map['name'] as String?) ?? '';
          found[addr] = PrinterDeviceInfo(
            name: name.isEmpty ? addr : name,
            type: 'bluetooth',
            address: addr,
            bonded: map['isBonded'] == true,
          );
        }, onError: (_) {
          if (!finished.isCompleted) finished.complete();
        });

        final discoveryPermitted = await _ensureDiscoveryPermission();
        if (discoveryPermitted) {
          // Tunggu stream sink siap di sisi native sebelum start.
          await Future.delayed(const Duration(milliseconds: 150));
          try {
            await _btChannel.invokeMethod('startDiscovery');
            await finished.future.timeout(const Duration(seconds: 12));
          } catch (_) {
            // Izin ditolak / framework menolak -> tetap pakai bonded list.
          }
        }
      } catch (_) {
        // Discovery tidak tersedia -> abaikan, bonded list tetap dipakai.
      } finally {
        await sub?.cancel();
        try {
          await _btChannel.invokeMethod('cancelDiscovery');
        } catch (_) {}
      }
      devices.addAll(found.values);
    }

    // USB: ambil daftar dari channel native yang sudah menyaring interface
    // berkelas printer (USB_CLASS_PRINTER). Bila channel tidak tersedia,
    // pakai plugin dan saring sendiri berdasarkan nama.
    try {
      final rawList =
          await _usbChannel.invokeMethod<List<dynamic>>('getPrinterClassDevices');
      for (final raw in rawList ?? const []) {
        final map = Map<String, dynamic>.from(raw as Map);
        devices.add(PrinterDeviceInfo(
          name: (map['productName'] ??
                  map['deviceName'] ??
                  map['manufacturerName'] ??
                  'USB Printer')
              .toString(),
          type: 'usb',
          vendorId: _toInt(map['vendorId']),
          productId: _toInt(map['productId']),
        ));
      }
    } catch (_) {
      // Channel native tidak tersedia -> fallback ke plugin.
      try {
        final usbList = await FlutterUsbPrinter.getUSBDeviceList();
        for (final raw in usbList) {
          final map = Map<String, dynamic>.from(raw);
          final name = (map['productName'] ?? map['deviceName'] ?? '')
              .toString();
          if (!_looksLikeUsbPrinter(name)) continue;
          devices.add(PrinterDeviceInfo(
            name: name.isEmpty ? 'USB Printer' : name,
            type: 'usb',
            vendorId: _toInt(map['vendorId']),
            productId: _toInt(map['productId']),
          ));
        }
      } catch (_) {
        // Tidak ada printer USB -> abaikan.
      }
    }

    if (devices.isEmpty && btError != null) {
      throw PrinterNotAvailableException(btError);
    }

    return devices;
  }

  static Future<bool> _hasPermissions() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _permissionChannel.invokeMethod('hasPrinterPermissions') ==
          true;
    } catch (_) {
      return false;
    }
  }

  static bool _looksLikeUsbPrinter(String name) {
    final label = name.toLowerCase();
    const markers = [
      'printer', 'pos-', 'pos ', 'thermal', 'esc/pos', 'rp80', 'rp58',
      'xprinter', 'gprinter', 'rtprinter', 'tm-', 't80', 't82', 't20',
      'zj-', 'pp8060', 'pt-210', 'pt-210e', 'mini printer',
    ];
    return markers.any(label.contains);
  }

  /// Cocokkan printer tersimpan dengan perangkat yang benar-benar ada
  /// sekarang. Dipakai sebelum cetak & saat pindai otomatis.
  static PrinterDeviceInfo? resolveSavedDevice(
    PrinterDeviceInfo? saved,
    List<PrinterDeviceInfo> available,
  ) {
    if (saved == null) return null;
    for (final d in available) {
      if (saved.type != d.type) continue;
      if (d.type == 'bluetooth' &&
          saved.address != null &&
          d.address == saved.address) {
        return d;
      }
      if (d.type == 'usb' &&
          saved.vendorId != null &&
          d.vendorId == saved.vendorId &&
          (saved.productId == null || d.productId == saved.productId)) {
        return d;
      }
    }
    return null;
  }

  /// Minta izin akses perangkat USB tertentu (wajib sebelum connect di
  /// Android 12+ / banyak OEM). Mengembalikan true bila sudah diizinkan.
  static Future<bool> ensureUsbPermission(PrinterDeviceInfo device) async {
    if (!Platform.isAndroid) return true;
    final vendorId = device.vendorId;
    final productId = device.productId;
    if (vendorId == null || productId == null) return false;
    try {
      final has = await _usbChannel.invokeMethod('hasUsbPermission',
          {'vendorId': vendorId, 'productId': productId});
      if (has == true) return true;

      final res = await _usbChannel
          .invokeMethod('requestUsbPermission',
              {'vendorId': vendorId, 'productId': productId})
          .timeout(const Duration(seconds: 90));
      if (res == true) return true;
      if (res == false) return false;

      // "pending": dialog izin sedang tampil, poll hasilnya.
      for (var i = 0; i < 40; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        final check = await _usbChannel.invokeMethod('hasUsbPermission',
            {'vendorId': vendorId, 'productId': productId});
        if (check == true) return true;
      }
      return false;
    } catch (_) {
      // Channel tidak tersedia (mis. non-Android) -> serahkan ke plugin.
      return true;
    }
  }

  static int? _toInt(dynamic v) {
    if (v is int) return v;
    if (v is String) {
      final cleaned = v.replaceAll(RegExp(r'[^0-9]'), '');
      return int.tryParse(cleaned.isEmpty ? v : cleaned) ??
          int.tryParse(v) ??
          (v.isNotEmpty ? v.codeUnitAt(0) : null);
    }
    return null;
  }

  static Future<bool> pairDevice(PrinterDeviceInfo device) async {
    if (!Platform.isAndroid) return false;
    final address = device.address;
    if (address == null || address.isEmpty) return false;
    if (!await _ensurePermissions()) return false;
    try {
      final ok = await FlutterBluetoothSerial.instance
          .bondDeviceAtAddress(address)
          .timeout(const Duration(seconds: 45));
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Kirim bytes mentah ke printer sesuai tipe perangkat.
  ///
  /// Dibatasi waktu keseluruhan (25 detik) supaya alur pembayaran tidak
  /// menggantung bila printer macet — kasir tetap bisa cetak ulang.
  static Future<void> sendBytes(
    PrinterDeviceInfo device,
    List<int> bytes,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    try {
      // Jaring pengaman bila ada jeda (mis. jeda antar percobaan) yang
      // melewati batas waktu.
      await _sendBytes(device, bytes, deadline)
          .timeout(const Duration(seconds: 26));
    } on TimeoutException {
      throw _printerTimeout();
    }
  }

  static PrinterNotAvailableException _printerTimeout() =>
      const PrinterNotAvailableException(
        'Printer tidak merespons dalam 25 detik. Pastikan printer menyala '
        'dan tidak sedang dipakai perangkat lain, lalu cetak ulang.',
      );

  /// Sisa waktu menuju [deadline] yang dibatasi [max].
  /// Melempar bila waktu sudah habis supaya retry tidak jalan terus.
  static Duration _remaining(DateTime deadline, Duration max) {
    final left = deadline.difference(DateTime.now());
    if (left <= Duration.zero) throw _printerTimeout();
    return left < max ? left : max;
  }

  static Future<void> _sendBytes(
    PrinterDeviceInfo device,
    List<int> bytes,
    DateTime deadline,
  ) async {
    if (device.type == 'bluetooth') {
      final address = device.address;
      if (address == null || address.isEmpty) {
        throw const PrinterNotAvailableException('Alamat Bluetooth printer belum ada');
      }
      if (!await _ensurePermissions()) {
        throw const PrinterNotAvailableException(
          'Izin Bluetooth belum diberikan. Buka Pengaturan aplikasi, '
          'izinkan Bluetooth, lalu coba cetak ulang.',
        );
      }
      try {
        await _btChannel.invokeMethod('cancelDiscovery');
      } catch (_) {}
      try {
        await FlutterBluetoothSerial.instance.cancelDiscovery();
      } catch (_) {}

      for (var attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0) {
          await Future.delayed(const Duration(seconds: 2));
        }
        final BluetoothConnection connection;
        final connectTimeout =
            _remaining(deadline, const Duration(seconds: 15));
        try {
          connection = await BluetoothConnection.toAddress(address)
              .timeout(connectTimeout);
        } on TimeoutException {
          continue;
        } catch (e) {
          if (attempt == 1) {
            final msg = e.toString().toLowerCase();
            if (msg.contains('securityexception') || msg.contains('permission')) {
              throw const PrinterNotAvailableException(
                'Izin Bluetooth dicabut. Buka Pengaturan aplikasi '
                'lalu izinkan Bluetooth, kemudian coba lagi.',
              );
            }
            if (msg.contains('bond') || msg.contains('pair') || msg.contains('auth')) {
              throw PrinterNotAvailableException(
                'Printer "${device.name}" belum dipasangkan. '
                'Pilih printer lalu ketuk Pasangkan terlebih dahulu.',
              );
            }
          }
          continue;
        }
        var sent = false;
        try {
          // Kirim bertahap per potongan: sebagian printer thermal menolak
          // paket besar sehingga struk terpotong. Timeout per potongan
          // membuat kegagalan ikut ter-retry, bukan menggantung.
          final data = Uint8List.fromList(bytes);
          const chunkSize = 768;
          for (var i = 0; i < data.length; i += chunkSize) {
            final end =
                (i + chunkSize < data.length) ? i + chunkSize : data.length;
            connection.output.add(data.sublist(i, end));
            await connection.output.allSent
                .timeout(const Duration(seconds: 8));
            if (end < data.length) {
              await Future.delayed(const Duration(milliseconds: 25));
            }
          }
          sent = true;
          await Future.delayed(const Duration(milliseconds: 400));
        } on PrinterNotAvailableException {
          // Batas waktu habis -> jangan ditelan oleh retry.
          rethrow;
        } catch (_) {
          // Kirim gagal (port sibuk / printer lemot) -> tutup koneksi lalu
          // biarkan loop mencoba sekali lagi.
          sent = false;
        } finally {
          try {
            await connection.close();
          } catch (_) {}
        }
        if (sent) return;
      }
      throw PrinterNotAvailableException(
        'Tidak dapat terhubung ke ${device.name}. Pastikan printer menyala, '
        'sudah dipasangkan, dan dalam jangkauan.',
      );
    } else {
      // Printer USB bisa dicabut/pasang ulang: identitas tersimpan bisa
      // basi. Cari ulang berdasarkan vendorId:productId sebelum connect.
      var target = await _liveUsbTarget(device) ?? device;

      final vendorId = target.vendorId;
      final productId = target.productId;
      if (vendorId == null || productId == null) {
        throw const PrinterNotAvailableException('ID perangkat USB printer belum ada');
      }
      if (!await ensureUsbPermission(target)) {
        throw PrinterNotAvailableException(
          'Izin akses USB untuk "${target.name}" ditolak. '
          'Colok ulang printer lalu izinkan akses perangkat USB.',
        );
      }

      Object? lastError;
      for (var attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0) {
          // Cari ulang perangkat: Android kadang baru selesai
          // menge-enumerasi ulang printer setelah dicolok.
          await Future.delayed(const Duration(milliseconds: 800));
          target = await _liveUsbTarget(device) ?? target;
        }
        final printer = FlutterUsbPrinter();
        final connectTimeout = _remaining(deadline, const Duration(seconds: 8));
        final writeTimeout = _remaining(deadline, const Duration(seconds: 10));
        try {
          await printer
              .connect(target.vendorId ?? vendorId,
                  target.productId ?? productId)
              .timeout(connectTimeout);
          await printer
              .write(Uint8List.fromList(bytes))
              .timeout(writeTimeout);
          return;
        } catch (e) {
          lastError = e;
        } finally {
          // Selalu tutup: koneksi USB yang menggantung membuat cetak
          // berikutnya langsung gagal.
          try {
            await printer.close();
          } catch (_) {}
        }
      }
      throw PrinterNotAvailableException(
        'Gagal mengirim data ke printer USB "${target.name}"'
        '${lastError == null ? '' : ' ($lastError)'}. '
        'Colok ulang printer lalu coba lagi.',
      );
    }
  }

  /// Printer USB yang benar-benar terpasang sekarang, untuk memperbarui
  /// identitas perangkat tersimpan. Null bila channel native tak tersedia.
  static Future<PrinterDeviceInfo?> _liveUsbTarget(
      PrinterDeviceInfo saved) async {
    try {
      final rawList = await _usbChannel
          .invokeMethod<List<dynamic>>('getPrinterClassDevices');
      final live = <PrinterDeviceInfo>[];
      for (final raw in rawList ?? const []) {
        final map = Map<String, dynamic>.from(raw as Map);
        live.add(PrinterDeviceInfo(
          name: (map['productName'] ?? map['deviceName'] ?? 'USB Printer')
              .toString(),
          type: 'usb',
          vendorId: _toInt(map['vendorId']),
          productId: _toInt(map['productId']),
        ));
      }
      return resolveSavedDevice(saved, live) ?? saved;
    } catch (_) {
      // Channel tidak ada -> pakai data tersimpan apa adanya.
      return null;
    }
  }

  /// Struk tes sederhana (ESC/POS).
  static Future<void> printTestPage(PrinterDeviceInfo device,
      {String title = 'POSQU Pro', String paperSize = '58mm'}) async {
    final width = paperSize == '80mm' ? 48 : 32;
    String line() => '-' * width;

    final buffer = <int>[0x1B, 0x40]; // init
    buffer.addAll(_enc('\n'));
    buffer.addAll([0x1B, 0x61, 0x01]); // align center
    buffer.addAll([0x1B, 0x45, 0x01]); // bold on
    buffer.addAll(_enc('$title\n'));
    buffer.addAll([0x1B, 0x45, 0x00]); // bold off
    buffer.addAll(_enc('Test Print\n'));
    buffer.addAll(_enc('${DateTime.now()}\n'));
    buffer.addAll([0x1B, 0x61, 0x00]); // align left
    buffer.addAll(_enc('${line()}\n'));
    buffer.addAll(_enc('Printer : ${device.name}\n'));
    buffer.addAll(_enc('Tipe    : ${device.type.toUpperCase()}\n'));
    buffer.addAll(_enc('${line()}\n'));
    buffer.addAll(_enc('Printer siap digunakan.\n\n\n'));
    buffer.addAll([0x1D, 0x56, 0x42, 0x00]); // cut

    await sendBytes(device, buffer);
  }

  /// Cetak struk transaksi langsung via BT/USB (ESC/POS).
  /// Fallback dilempar sebagai exception bila gagal.
  static Future<void> printReceipt(
    PrinterDeviceInfo device,
    Sale sale, {
    String headerTitle = 'POSQU Pro',
    String headerSubtitle = '',
    String footerNote = 'Terima kasih sudah berbelanja.',
    String paperSize = '58mm',
    bool showSku = true,
    bool showDiscount = true,
    bool showTax = true,
  }) async {
    final width = paperSize == '80mm' ? 48 : 32;
    String money(double v) => CurrencyFormatter.formatWithoutSymbol(v);

    String row(String label, String value) {
      final space = width - label.length - value.length;
      if (space <= 0) return '$label $value';
      return '$label${' ' * space}$value';
    }

    String line() => '-' * width;

    String two(int v) => v.toString().padLeft(2, '0');
    final d = sale.createdAt.toLocal();
    final dateStr =
        '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';

    final buffer = <int>[0x1B, 0x40];
    buffer.addAll([0x1B, 0x61, 0x01]);
    buffer.addAll([0x1B, 0x45, 0x01]);
    buffer.addAll(_enc('$headerTitle\n\n'));
    buffer.addAll([0x1B, 0x45, 0x00]);
    if (headerSubtitle.isNotEmpty) {
      buffer.addAll(_enc('$headerSubtitle\n'));
    }
    buffer.addAll([0x1B, 0x61, 0x00]);
    buffer.addAll(_enc('${line()}\n'));
    buffer.addAll(_enc('No  : ${sale.invoiceNo}\n'));
    buffer.addAll(_enc('Tgl : $dateStr\n'));
    final customer = sale.customerName?.trim();
    if (customer != null && customer.isNotEmpty) {
      buffer.addAll(_enc('Pel : $customer\n'));
    }
    buffer.addAll(_enc('${line()}\n'));

    for (final item in sale.items) {
      buffer.addAll(_enc('${item.name}\n'));
      if (showSku && item.sku.isNotEmpty) {
        buffer.addAll(_enc('  [${item.sku}]\n'));
      }
      buffer.addAll(
        _enc('${row("${item.qty} x ${money(item.price)}", money(item.lineTotal))}\n'),
      );
    }

    buffer.addAll(_enc('${line()}\n'));
    buffer.addAll(_enc('${row('Subtotal', money(sale.subtotal))}\n'));
    if (showDiscount) {
      buffer.addAll(_enc('${row('Diskon', money(sale.discount))}\n'));
    }
    if (showTax) {
      buffer.addAll(_enc('${row('Pajak', money(sale.tax))}\n'));
    }
    buffer.addAll(_enc('${line()}\n'));
    buffer.addAll([0x1B, 0x45, 0x01]);
    buffer.addAll(_enc('${row('TOTAL', money(sale.total))}\n'));
    buffer.addAll([0x1B, 0x45, 0x00]);
    buffer.addAll(_enc(
        '${row('Bayar (${sale.paymentMethod.toUpperCase()})', money(sale.paidAmount))}\n'));
    if (sale.changeAmount > 0.5) {
      buffer.addAll(_enc('${row('Kembali', money(sale.changeAmount))}\n'));
    }
    buffer.addAll(_enc('${line()}\n'));
    buffer.addAll([0x1B, 0x61, 0x01]);
    buffer.addAll(_enc('$footerNote\n\n\n'));
    buffer.addAll([0x1D, 0x56, 0x42, 0x00]);

    await sendBytes(device, buffer);
  }
}
