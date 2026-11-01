import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/core/network/network_info.dart';
import 'package:posqu_mobile_lite/data/datasources/local/database/app_database.dart';
import 'package:posqu_mobile_lite/data/datasources/remote/return_remote_datasource.dart';
import 'package:posqu_mobile_lite/data/repositories/return_repository_impl.dart';
import 'package:posqu_mobile_lite/domain/entities/return.dart';

/// Kontrak retur + stok (audit Android):
/// - retur jual MENAMBAH stok lokal (barang kembali ke gudang),
/// - retur beli MENGURANGI stok lokal (dibatasi ≥ 0),
/// - penyimpanan retur + perubahan stok ATOMIK dalam satu transaksi,
/// - id retur sama dua kali TIDAK menggandakan pemulihan stok (idempoten),
/// - produk yang tidak ada / tipe tak dikenal tidak membuat simpanan gagal.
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

Return _retur({
  String id = '',
  required String type,
  List<ReturnItem> items = const [],
  String reason = 'Barang rusak',
}) {
  final now = DateTime.now();
  return Return(
    id: id,
    returnNumber: 'RET-${now.microsecondsSinceEpoch}',
    type: type,
    userId: 'u1',
    returnDate: now,
    reason: reason,
    status: 'completed',
    total: items.fold<double>(0, (sum, i) => sum + i.subtotal),
    createdAt: now,
    updatedAt: now,
    items: items,
  );
}

ReturnItem _item(String productId, int qty, {double price = 10000}) {
  return ReturnItem(
    id: '',
    returnId: '',
    productId: productId,
    quantity: qty.toDouble(),
    price: price,
    subtotal: price * qty,
    reason: 'Barang rusak',
  );
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late ReturnRepositoryImpl repository;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_return_stock');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = ReturnRepositoryImpl(
      database: db,
      remoteDataSource: ReturnRemoteDataSource(Dio()),
      networkInfo: _FakeNetwork(),
    );
  });

  tearDown(() async {
    await db.close();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('retur jual menambah stok (akumulasi per produk) & retur tersimpan', () async {
    final p1 = await _seedProduct(db, sku: 'SKU-1', name: 'Kopi', stock: 5);
    final p2 = await _seedProduct(db, sku: 'SKU-2', name: 'Teh', stock: 10);

    final result = await repository.createReturn(_retur(
      type: 'sale',
      items: [
        _item(p1, 1),
        _item(p1, 2),
        _item(p2, 3),
      ],
    ));
    expect(result.isRight(), isTrue, reason: 'retur harus tersimpan');

    expect(await _stockOf(db, p1), 8, reason: 'stok p1: 5 + (1+2)');
    expect(await _stockOf(db, p2), 13, reason: 'stok p2: 10 + 3');

    final saved = await repository.getReturns();
    final list = saved.getOrElse(() => []);
    expect(list, hasLength(1), reason: 'retur muncul di daftar lokal');
    expect(list.single.items, hasLength(3));

    final rows = await db.returnDao.getAll();
    expect(rows.single.isSynced, isFalse, reason: 'menunggu sinkronisasi');
  });

  test('retur beli mengurangi stok dan tidak pernah minus', () async {
    final p = await _seedProduct(db, sku: 'SKU-3', name: 'Mie', stock: 4);

    final result = await repository.createReturn(_retur(
      type: 'purchase',
      items: [_item(p, 10)],
    ));
    expect(result.isRight(), isTrue);
    expect(await _stockOf(db, p), 0, reason: 'clamped di 0 (4 - 10)');
  });

  test('id retur sama tidak menggandakan pemulihan stok (idempoten)', () async {
    final p = await _seedProduct(db, sku: 'SKU-4', name: 'Snack', stock: 5);

    final first = await repository.createReturn(
        _retur(id: 'r-fixed', type: 'sale', items: [_item(p, 2)]));
    expect(first.isRight(), isTrue);
    expect(await _stockOf(db, p), 7);

    final second = await repository.createReturn(
        _retur(id: 'r-fixed', type: 'sale', items: [_item(p, 2)]));
    expect(second.isLeft(), isTrue, reason: 'id sama = duplikat, ditolak');
    expect(await _stockOf(db, p), 7, reason: 'stok tidak naik dua kali');

    final rows = await db.returnDao.getAll();
    expect(rows, hasLength(1), reason: 'hanya satu baris retur tersimpan');
  });

  test('produk tidak ditemukan tetap menyimpan retur tanpa gagal', () async {
    final result = await repository.createReturn(_retur(
      type: 'sale',
      items: [_item('ghost-product', 2)],
    ));
    expect(result.isRight(), isTrue, reason: 'stok dilewati, retur tetap ada');

    final rows = await db.returnDao.getAll();
    expect(rows, hasLength(1));
  });

  test('tipe tidak dikenal tidak mengubah stok', () async {
    final p = await _seedProduct(db, sku: 'SKU-5', name: 'Gula', stock: 5);

    final result = await repository.createReturn(_retur(
      type: 'exchange',
      items: [_item(p, 2)],
    ));
    expect(result.isRight(), isTrue);
    expect(await _stockOf(db, p), 5, reason: 'tanpa aturan stok untuk tipe ini');
  });
}
