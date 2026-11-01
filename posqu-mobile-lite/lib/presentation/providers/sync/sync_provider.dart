import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/constants/env_config.dart';
import '../../../core/network/connection_status_provider.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/mobile_api_gate.dart';
import '../../../data/datasources/local/database/app_database.dart';
import '../../../data/datasources/remote/cash_transaction_remote_datasource.dart';
import '../../../data/datasources/remote/purchase_remote_datasource.dart';
import '../../../data/datasources/remote/return_remote_datasource.dart';
import '../../../data/datasources/remote/shift_remote_datasource.dart';
import '../../../data/repositories/category_repository_impl.dart';
import '../../../data/repositories/customer_repository_impl.dart';
import '../../../data/repositories/product_repository_impl.dart';
import '../../../data/repositories/sale_repository_impl.dart';
import '../../../data/repositories/supplier_repository_impl.dart';
import '../../../data/repositories/receivable_repository_impl.dart';
import '../../../data/repositories/payable_repository_impl.dart';
import '../auth/auth_provider.dart';
import '../auth/auth_state.dart';
import '../plan/plan_provider.dart';
import '../product/product_provider.dart';
import '../sale/sale_provider.dart';
import '../unit/unit_provider.dart';

class SyncStatusInfo {
  final int pendingSales;
  final int pendingProducts;
  final int pendingCategories;
  final int pendingCustomers;
  final int pendingSuppliers;
  final int pendingShifts;
  final int pendingPurchases;
  final int pendingReturns;
  final int pendingCashTransactions;
  final int pendingReceivables;
  final int pendingPayables;
  final DateTime? lastSync;

  const SyncStatusInfo({
    this.pendingSales = 0,
    this.pendingProducts = 0,
    this.pendingCategories = 0,
    this.pendingCustomers = 0,
    this.pendingSuppliers = 0,
    this.pendingShifts = 0,
    this.pendingPurchases = 0,
    this.pendingReturns = 0,
    this.pendingCashTransactions = 0,
    this.pendingReceivables = 0,
    this.pendingPayables = 0,
    this.lastSync,
  });

  int get totalPending =>
      pendingSales +
      pendingProducts +
      pendingCategories +
      pendingCustomers +
      pendingSuppliers +
      pendingShifts +
      pendingPurchases +
      pendingReturns +
      pendingCashTransactions +
      pendingReceivables +
      pendingPayables;
}

/// Status sinkronisasi nyata: hitungan data lokal yang belum terkirim
/// ke server + waktu sinkronisasi terakhir.
/// Paket Free (starter): database & sync nonaktif → pending selalu 0 (data hanya lokal SQLite)
final syncStatusProvider = FutureProvider<SyncStatusInfo>((ref) async {
  final canSync = ref.watch(canSyncProvider);
  final db = ref.read(appDatabaseProvider);

  // Free: tidak pakai PostgreSQL, jadi tidak ada pending ke server
  if (!canSync) {
    final box = Hive.isBoxOpen('cache') ? Hive.box('cache') : await Hive.openBox('cache');
    final lastMs = box.get('last_sync_at') as int?;
    return SyncStatusInfo(
      lastSync: lastMs != null ? DateTime.fromMillisecondsSinceEpoch(lastMs) : null,
    );
  }

  final sales = await db.saleDao.getUnsynced();
  final products = await db.productDao.getUnsynced();
  final categories = await db.categoryDao.getUnsynced();
  final customers = await db.customerDao.getUnsynced();
  final suppliers = await db.supplierDao.getUnsynced();
  final shifts = await db.cashierShiftDao.getUnsynced();
  final purchases = await db.purchaseDao.getUnsynced();
  final returns = await db.returnDao.getUnsynced();
  final cashTx = await db.cashTransactionDao.getUnsynced();
  final receivables = await db.receivableDao.getUnsynced();
  final payables = await db.payableDao.getUnsynced();

  final box = Hive.isBoxOpen('cache') ? Hive.box('cache') : await Hive.openBox('cache');
  final lastMs = box.get('last_sync_at') as int?;

  return SyncStatusInfo(
    pendingSales: sales.length,
    pendingProducts: products.length,
    pendingCategories: categories.length,
    pendingCustomers: customers.length,
    pendingSuppliers: suppliers.length,
    pendingShifts: shifts.length,
    pendingPurchases: purchases.length,
    pendingReturns: returns.length,
    pendingCashTransactions: cashTx.length,
    pendingReceivables: receivables.length,
    pendingPayables: payables.length,
    lastSync:
        lastMs != null ? DateTime.fromMillisecondsSinceEpoch(lastMs) : null,
  );
});

/// Penyebab terakhir sinkronisasi tidak jalan/gagal — ditampilkan di layar
/// Sinkronisasi supaya user tahu ALASANNYA (mis. "server tidak terjangkau di
/// WiFi ini"), bukan cuma "periksa koneksi". null = tidak ada masalah.
final syncErrorProvider = StateProvider<String?>((ref) => null);

/// Hasil "Tes Koneksi ke Server" terakhir (layar Sinkronisasi).
final connectionTestProvider = StateProvider<String?>((ref) => null);

class SyncActions {
  final Ref _ref;
  bool _isSyncing = false;
  DateTime? _lastPlanRefreshAt;

  SyncActions(this._ref);

  void _setError(String message) {
    try {
      _ref.read(syncErrorProvider.notifier).state = message;
    } catch (_) {}
  }

  void _clearError() {
    try {
      _ref.read(syncErrorProvider.notifier).state = null;
    } catch (_) {}
  }

  String _describe(Object e) {
    if (e is DioException) return describeDioError(e);
    return 'Sinkronisasi gagal: $e';
  }

  /// Sinkronisasi hanya diizinkan kalau paket tenant mengizinkan (canSync).
  /// KUNCI: `tenantPlanProvider` yang pernah gagal/offline saat pertama fetch
  /// ikut ter-cache null → canSync=false permanen walau sudah online lagi
  /// (gejala "sinkron tidak jalan" di WiFi). Kalau plan belum termuat,
  /// refresh dulu (dengan throttle) sebelum menyerah.
  Future<bool> _ensurePlanAllowsSync() async {
    if (_ref.read(canSyncProvider)) return true;

    final planAsync = _ref.read(tenantPlanProvider);
    final planLoaded =
        !planAsync.isLoading && !planAsync.hasError && planAsync.valueOrNull != null;
    if (planLoaded) {
      // Paket sudah jelas (mis. Starter/Free) → banner di layar yang menjelaskan.
      return false;
    }

    final now = DateTime.now();
    if (_lastPlanRefreshAt != null &&
        now.difference(_lastPlanRefreshAt!) < const Duration(seconds: 15)) {
      _setError('Paket langganan belum termuat — coba lagi sebentar lagi.');
      return false;
    }
    _lastPlanRefreshAt = now;
    _ref.invalidate(tenantPlanProvider);
    try {
      await _ref
          .read(tenantPlanProvider.future)
          .timeout(const Duration(seconds: 12));
    } catch (_) {}
    if (_ref.read(canSyncProvider)) return true;
    _setError('Gagal memuat paket langganan dari server — sinkronisasi ditunda.');
    return false;
  }

  /// Memicu sinkronisasi dua arah untuk semua entitas:
  /// push pending lokal -> tarik data server -> simpan waktu sync.
  /// Urutan: kategori & supplier dulu (dependensi produk), lalu produk, pelanggan, penjualan, shift, purchase, return, cash.
  /// Paket Free: sync nonaktif (hanya SQLite lokal) → return false.
  /// Guard mutex mencegah double-push concurrent (B21).
  Future<bool> syncNow() async {
    // Sinkronisasi hanya boleh jalan saat sesi login masih ada. Setelah
    // logout (atau sesi hangus), timer sinkronisasi bisa saja masih hidup —
    // jangan sampai menimpa/menarik data memakai token yang sudah dihapus.
    final authed = _ref
        .read(authStateProvider)
        .maybeWhen(authenticated: (_) => true, orElse: () => false);
    if (!authed) {
      _setError('Tidak ada sesi login aktif — sinkronisasi dilewati.');
      return false;
    }
    if (_isSyncing) return false;

    // Bukti nyata server terjangkau dari jaringan INI (bisa beda WiFi vs Seluler)
    // sebelum menarik/mendorong apa pun — kalau gagal, penyebabnya langsung
    // tampil di layar, bukan diam-diam tidak jalan.
    final probe = await _ref.read(dioClientProvider).probeServer();
    if (!probe.ok) {
      _setError(
          'Server tidak terjangkau dari jaringan ini: ${probe.message} (${probe.millis} ms)');
      return false;
    }

    if (!await _ensurePlanAllowsSync()) return false;

    _clearError();
    _isSyncing = true;
    try {
      await _ref.read(categoryRepositoryProvider).getCategories();
      await _ref.read(supplierRepositoryProvider).getSuppliers();
      await _ref.read(customerRepositoryProvider).getCustomers();
      // Tarik SEMUA produk (semua halaman), bukan hanya 500 pertama.
      await _ref.read(productRepositoryProvider).syncProducts(force: true);
      await _ref.read(saleRepositoryProvider).getSales();
      await _pushPendingShifts();
      await _pushPendingPurchases();
      await _pushPendingReturns();
      await _pushPendingCashTransactions();
      await _ref.read(receivableRepositoryProvider).getReceivables();
      await _ref.read(payableRepositoryProvider).getPayables();

      // Segarkan daftar satuan dari server (tombol/sumber dropdown produk).
      _ref.invalidate(unitsProvider);
      try {
        await _ref.read(unitsProvider.future);
      } catch (_) {}

      final box = Hive.isBoxOpen('cache') ? Hive.box('cache') : await Hive.openBox('cache');
      await box.put('last_sync_at', DateTime.now().millisecondsSinceEpoch);

      // Segarkan daftar yang sedang tampil setelah data server masuk.
      _ref.invalidate(productListProvider);
      _ref.invalidate(productSearchProvider);
      _ref.invalidate(lowStockProductsProvider);
      _ref.invalidate(saleListProvider);
      // Catatan: _pushPending* bisa saja menulis syncErrorProvider (data gagal
      // terkirim) — sengaja tidak ditimpa di sini agar tetap terlihat.
      return true;
    } catch (e) {
      _setError(_describe(e));
      return false;
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _pushPendingShifts() async {
    try {
      final db = _ref.read(appDatabaseProvider);
      final remote = _ref.read(shiftRemoteDataSourceProvider);
      final pending = await db.cashierShiftDao.getUnsynced();
      for (final s in pending) {
        try {
          if (s.status == 'OPEN') {
            await remote.openShift({
              'id': s.id,
              'cashierId': s.cashierId,
              'branchId': s.branchId,
              'openingCash': s.openingCash,
              'openNote': s.openNote,
              'openedAt': s.openedAt.toIso8601String(),
            });
          } else {
            await remote.closeShift(s.id, {
              'closedAt': s.closedAt?.toIso8601String(),
              'cashCounted': s.cashCounted,
              'cashSystem': s.cashSystem,
              'cashDifference': s.cashDifference,
              'totalSales': s.totalSales,
              'totalCash': s.totalCash,
              'totalQris': s.totalQris,
              'totalTransfer': s.totalTransfer,
              'totalEwallet': s.totalEwallet,
              'transactionCount': s.transactionCount,
              'closeNote': s.closeNote,
            });
          }
          await db.cashierShiftDao.markSynced([s.id]);
        } catch (e) {
          _setError('Gagal mengirim data shift ke server: ${_describe(e)}');
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> _pushPendingPurchases() async {
    try {
      final db = _ref.read(appDatabaseProvider);
      final remote = _ref.read(purchaseRemoteDataSourceProvider);
      final pending = await db.purchaseDao.getUnsynced();
      for (final p in pending) {
        try {
          final items = await db.purchaseDao.getItems(p.id);
          await remote.createPurchase({
            'id': p.id,
            'orderNo': p.orderNo,
            'supplierId': p.supplierId,
            'status': p.status,
            'subtotal': p.subtotal,
            'tax': p.tax,
            'total': p.total,
            'notes': p.notes,
            'createdAt': p.createdAt.toIso8601String(),
            'items': items.map((i) => {'productId': i.productId, 'qty': i.qty, 'price': i.costPrice}).toList(),
          });
          await db.purchaseDao.markSynced([p.id]);
        } catch (e) {
          _setError('Gagal mengirim pembelian ke server: ${_describe(e)}');
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> _pushPendingReturns() async {
    try {
      final db = _ref.read(appDatabaseProvider);
      final remote = _ref.read(returnRemoteDataSourceProvider);
      final pending = await db.returnDao.getUnsynced();
      for (final r in pending) {
        try {
          final items = await db.returnDao.getItems(r.id);
          await remote.createReturn({
            'id': r.id,
            'returnNumber': r.returnNumber,
            'saleId': r.saleId,
            'type': r.type,
            'reason': r.reason,
            'total': r.total,
            'items': items.map((i) => {'productId': i.productId, 'quantity': i.quantity, 'price': i.price}).toList(),
          });
          await db.returnDao.markSynced([r.id]);
        } catch (e) {
          _setError('Gagal mengirim retur ke server: ${_describe(e)}');
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> _pushPendingCashTransactions() async {
    try {
      final db = _ref.read(appDatabaseProvider);
      final remote = _ref.read(cashTransactionRemoteDataSourceProvider);
      final pending = await db.cashTransactionDao.getUnsynced();
      for (final c in pending) {
        try {
          await remote.createTransaction({
            'id': c.id,
            'shiftId': c.shiftId,
            'type': c.type,
            'category': c.category,
            'amount': c.amount,
            'description': c.description,
            'transactionDate': c.transactionDate.toIso8601String(),
            'userId': c.userId,
          });
          await db.cashTransactionDao.markSynced([c.id]);
        } catch (e) {
          _setError('Gagal mengirim transaksi kas ke server: ${_describe(e)}');
          break;
        }
      }
    } catch (_) {}
  }
}

final syncActionProvider = Provider<SyncActions>((ref) {
  return SyncActions(ref);
});

/// Auto-sync periodik & saat koneksi pulih — memastikan sinkronisasi selalu bisa jalan.
/// - Timer periodik SELALU dipasang (termasuk saat plan belum termuat), supaya
///   rencana langganan yang ter-cache null saat offline bisa dicoba ulang
///   otomatis — dulu timer tidak pernah terpasang kalau canSync=false,
///   akibatnya sinkron mati permanen walau status koneksi terlihat online.
/// - Koneksi pulih → reset endpoint gate (404/501 lama) + refresh plan + sync.
final syncSchedulerProvider = Provider<void>((ref) {
  Timer? timer;

  Future<void> runSync() async {
    if (!ref.read(isOnlineProvider)) return;
    // Sesudah logout timer masih hidup — jangan jalan / jangan menulis error.
    final authed = ref
        .read(authStateProvider)
        .maybeWhen(authenticated: (_) => true, orElse: () => false);
    if (!authed) return;
    final ok = await ref.read(syncActionProvider).syncNow();
    if (ok) ref.invalidate(syncStatusProvider);
  }

  void schedule() {
    timer?.cancel();
    final intervalMin = EnvConfig.syncIntervalMinutes;
    timer = Timer.periodic(Duration(minutes: intervalMin), (_) => runSync());
  }

  // Dengarkan online/offline → auto-sync saat kembali online
  ref.listen<bool>(isOnlineProvider, (prev, next) {
    if (next == true && prev == false) {
      // Kembali online: gate 404/501 yang mematikan endpoint saat jaringan
      // rusak di-reset, dan plan yang ter-cache null saat offline di-refresh.
      MobileApiGate.reset();
      final planAsync = ref.read(tenantPlanProvider);
      if (planAsync.valueOrNull == null) ref.invalidate(tenantPlanProvider);
      Future.delayed(const Duration(seconds: 2), runSync);
    }
  });

  // Dengarkan paket berubah (free ↔ pro) → tarik data saat pertama kali
  // sync diizinkan (mis. sesudah plan selesai dimuat).
  ref.listen<bool>(canSyncProvider, (prev, next) {
    if (prev != true && next == true) {
      Future.delayed(const Duration(seconds: 2), runSync);
    }
  });

  // Login/restore sesi → langsung tarik data server sekali (jangan tunggu
  // interval 5 menit, supaya produk langsung lengkap setelah login).
  // Logout → bersihkan sisa pesan error sinkronisasi.
  ref.listen<AuthState>(authStateProvider, (prev, next) {
    final wasAuthed =
        prev?.maybeWhen(authenticated: (_) => true, orElse: () => false) ??
            false;
    final isAuthed =
        next.maybeWhen(authenticated: (_) => true, orElse: () => false);
    if (!wasAuthed && isAuthed) {
      Future.delayed(const Duration(seconds: 2), runSync);
    } else if (wasAuthed && !isAuthed) {
      ref.read(syncErrorProvider.notifier).state = null;
    }
  });

  schedule();
  ref.onDispose(() => timer?.cancel());
  return;
});
