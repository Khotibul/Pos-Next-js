import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/core/network/network_info.dart';
import 'package:posqu_mobile_lite/data/datasources/local/database/app_database.dart';
import 'package:posqu_mobile_lite/data/datasources/remote/category_remote_datasource.dart';
import 'package:posqu_mobile_lite/data/datasources/remote/purchase_remote_datasource.dart';
import 'package:posqu_mobile_lite/data/datasources/remote/supplier_remote_datasource.dart';
import 'package:posqu_mobile_lite/data/repositories/category_repository_impl.dart';
import 'package:posqu_mobile_lite/data/repositories/purchase_repository_impl.dart';
import 'package:posqu_mobile_lite/data/repositories/supplier_repository_impl.dart';
import 'package:posqu_mobile_lite/domain/entities/category.dart';
import 'package:posqu_mobile_lite/domain/entities/purchase.dart';
import 'package:posqu_mobile_lite/domain/entities/supplier.dart';

/// Jalur persistensi yang dipanggil form (audit: form dulu cuma stub):
/// - pembelian: createPurchase → item tersimpan + stok produk NAIK,
/// - kategori: create → terdaftar, update → nama berubah & desc bisa dikosongkan,
/// - supplier: create → terdaftar, update → data berubah & npwp dipertahankan.
class _FakeNetwork implements NetworkInfo {
  @override
  Future<bool> get isConnected async => false;

  @override
  Future<bool> get hasInternetAccess async => false;

  @override
  Future<String> get connectionType async => 'Test';

  @override
  Stream<bool> get onConnectivityChanged => const Stream<bool>.empty();
}

Future<String> _seedProduct(
  AppDatabase db, {
  required String sku,
  required String name,
  required int stock,
}) async {
  await db.productDao.insertProduct(ProductsTableCompanion.insert(
    sku: sku,
    name: name,
    stock: Value(stock),
  ));
  final product = await db.productDao.getBySku(sku);
  return product!.id;
}

Future<int> _stockOf(AppDatabase db, String productId) async {
  final product = await db.productDao.getById(productId);
  return product!.stock;
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late PurchaseRepositoryImpl purchaseRepository;
  late CategoryRepositoryImpl categoryRepository;
  late SupplierRepositoryImpl supplierRepository;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_form_persistence');
    Hive.init(tempDir.path);
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final network = _FakeNetwork();
    purchaseRepository = PurchaseRepositoryImpl(
      database: db,
      remoteDataSource: PurchaseRemoteDataSource(Dio()),
      networkInfo: network,
    );
    categoryRepository = CategoryRepositoryImpl(
      database: db,
      remoteDataSource: CategoryRemoteDataSource(Dio()),
      networkInfo: network,
    );
    supplierRepository = SupplierRepositoryImpl(
      database: db,
      remoteDataSource: SupplierRemoteDataSource(Dio()),
      networkInfo: network,
    );
  });

  tearDown(() async {
    await db.close();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('createPurchase menyimpan item & menambah stok produk (tanpa varian)', () async {
    final a = await _seedProduct(db, sku: 'SKU-A', name: 'Kopi', stock: 5);
    final b = await _seedProduct(db, sku: 'SKU-B', name: 'Roti', stock: 2);
    final now = DateTime.now();

    final result = await purchaseRepository.createPurchase(Purchase(
      id: 'pur-1',
      orderNo: 'INV-PO-1',
      status: 'RECEIVED',
      subtotal: 50000,
      tax: 0,
      total: 50000,
      notes: 'restock',
      createdAt: now,
      updatedAt: now,
      items: [
        PurchaseItem(
          id: 'pi-1',
          purchaseOrderId: 'pur-1',
          productId: a,
          name: 'Kopi',
          sku: 'SKU-A',
          qty: 3,
          costPrice: 10000,
          lineTotal: 30000,
        ),
        PurchaseItem(
          id: 'pi-2',
          purchaseOrderId: 'pur-1',
          productId: b,
          name: 'Roti',
          sku: 'SKU-B',
          qty: 4,
          costPrice: 5000,
          lineTotal: 20000,
        ),
      ],
    ));
    expect(result.isRight(), isTrue, reason: 'pembelian harus tersimpan');

    expect(await _stockOf(db, a), 8, reason: 'stok A: 5 + 3');
    expect(await _stockOf(db, b), 6, reason: 'stok B: 2 + 4');

    final items = await db.purchaseDao.getItems('pur-1');
    expect(items, hasLength(2));

    final pending = await db.purchaseDao.getUnsynced();
    expect(pending, hasLength(1), reason: 'menunggu sinkronisasi');

    final list = (await purchaseRepository.getPurchases()).getOrElse(() => []);
    expect(list, hasLength(1));
    expect(list.single.orderNo, 'INV-PO-1');
    expect(list.single.status, 'RECEIVED');
    expect(list.single.total, 50000);
  });

  test('kategori: create terdaftar, update mengubah nama & mengosongkan deskripsi', () async {
    final now = DateTime.now();
    final created = await categoryRepository.createCategory(Category(
      id: 'cat-1',
      name: 'Minuman',
      description: 'Dingin',
      createdAt: now,
      updatedAt: now,
    ));
    expect(created.isRight(), isTrue);

    final list = (await categoryRepository.getCategories()).getOrElse(() => []);
    expect(list.map((c) => c.name), contains('Minuman'));

    final before = (await categoryRepository.getCategory('cat-1'))
        .getOrElse(() => Category(id: '', name: '', createdAt: now, updatedAt: now));
    final updated = await categoryRepository.updateCategory(Category(
      id: before.id,
      name: 'Minuman Dingin',
      description: null,
      icon: before.icon,
      color: before.color,
      isActive: before.isActive,
      productCount: before.productCount,
      createdAt: before.createdAt,
      updatedAt: DateTime.now(),
    ));
    expect(updated.isRight(), isTrue);

    final fetched = (await categoryRepository.getCategory('cat-1'))
        .getOrElse(() => Category(id: '', name: '', createdAt: now, updatedAt: now));
    expect(fetched.name, 'Minuman Dingin');
    expect(fetched.description, isNull,
        reason: 'desc dikosongkan di form harus terhapus di DB');
  });

  test('supplier: create terdaftar, update mengubah data & mempertahankan npwp', () async {
    final now = DateTime.now();
    final created = await supplierRepository.createSupplier(Supplier(
      id: 'sup-1',
      name: 'PT Maju',
      phone: '0812',
      npwp: '1234567890',
      createdAt: now,
      updatedAt: now,
    ));
    expect(created.isRight(), isTrue);

    final before = (await supplierRepository.getSupplier('sup-1'))
        .getOrElse(() => Supplier(id: '', name: '', createdAt: now, updatedAt: now));
    expect(before.phone, '0812');
    expect(before.npwp, '1234567890');

    // Meniru alur form: telepon dikosongkan, nama diubah, npwp dipertahankan.
    final updated = await supplierRepository.updateSupplier(Supplier(
      id: before.id,
      name: 'PT Maju Jaya',
      phone: null,
      email: before.email,
      address: before.address,
      city: before.city,
      contactPerson: before.contactPerson,
      npwp: before.npwp,
      isActive: before.isActive,
      createdAt: before.createdAt,
      updatedAt: DateTime.now(),
    ));
    expect(updated.isRight(), isTrue);

    final fetched = (await supplierRepository.getSupplier('sup-1'))
        .getOrElse(() => Supplier(id: '', name: '', createdAt: now, updatedAt: now));
    expect(fetched.name, 'PT Maju Jaya');
    expect(fetched.phone, isNull, reason: 'telepon kosong → null');
    expect(fetched.npwp, '1234567890', reason: 'npwp tidak boleh hilang');
  });

  test('deletePurchase menghapus baris+item dan membalik stok', () async {
    final p = await _seedProduct(db, sku: 'SKU-D', name: 'Sirup', stock: 10);
    final now = DateTime.now();

    final created = await purchaseRepository.createPurchase(Purchase(
      id: 'pur-del',
      orderNo: 'INV-DEL',
      status: 'RECEIVED',
      subtotal: 30000,
      tax: 0,
      total: 30000,
      createdAt: now,
      updatedAt: now,
      items: [
        PurchaseItem(
          id: 'pi-del',
          purchaseOrderId: 'pur-del',
          productId: p,
          name: 'Sirup',
          sku: 'SKU-D',
          qty: 3,
          costPrice: 10000,
          lineTotal: 30000,
        ),
      ],
    ));
    expect(created.isRight(), isTrue);
    expect(await _stockOf(db, p), 13, reason: 'pembelian menambah stok dulu');

    final deleted = await purchaseRepository.deletePurchase('pur-del');
    expect(deleted.isRight(), isTrue);
    expect(await _stockOf(db, p), 10, reason: 'hapus pembelian membalik stok');
    expect(await db.purchaseDao.getById('pur-del'), isNull);
    expect(await db.purchaseDao.getItems('pur-del'), isEmpty,
        reason: 'item harus ikut terhapus');
    expect(
      (await purchaseRepository.getPurchases()).getOrElse(() => []),
      isEmpty,
    );
  });
}
