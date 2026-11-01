import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/data/datasources/local/database/app_database.dart';

/// Regresi bug "Pembayaran gagal: InvalidDataException ... sku/name required":
/// penyimpan stok saat checkout dulu memakai insertOnConflictUpdate dengan
/// kompanion parsial (id+stock+variantsJson), yang divalidasi Drift sebagai
/// INSERT gagal karena kolom wajib (sku, name) dianggap kosong.
/// Sekarang memakai ProductDao.updateStockAndVariants (UPDATE murni).
void main() {
  late AppDatabase db;
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_checkout_stock');
    Hive.init(tempDir.path);
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('updateStockAndVariants menurunkan stok & memperbarui varian produk', () async {
    await db.productDao.insertProduct(ProductsTableCompanion.insert(
      sku: 'SKU-1',
      name: 'Kopi Sachet',
      stock: const Value(75),
    ));
    final product = await db.productDao.getBySku('SKU-1');
    expect(product, isNotNull);

    const newVariants = '[{"id":"v1","productId":"p1","sku":"V1","name":"Varian 1","price":1000,"stock":3}]';
    await db.productDao.updateStockAndVariants(product!.id, 74, newVariants);

    final updated = await db.productDao.getById(product.id);
    expect(updated, isNotNull);
    expect(updated!.stock, 74);
    expect(updated.variantsJson, newVariants);
    // Kolom wajib lain tidak tersentuh.
    expect(updated.sku, 'SKU-1');
    expect(updated.name, 'Kopi Sachet');
  });

  test('updateStockAndVariants tidak melempar meski kompanion tanpa kolom wajib', () async {
    await db.productDao.insertProduct(ProductsTableCompanion.insert(
      sku: 'SKU-2',
      name: 'Teh Gelss',
      stock: const Value(10),
    ));
    final product = await db.productDao.getBySku('SKU-2');

    // Jalur lama (insertOnConflictUpdate parsial) akan throw InvalidDataException.
    // Jalur baru harus tetap sukses tanpa kolom wajib.
    await expectLater(
      db.productDao.updateStockAndVariants(product!.id, 5, '[]'),
      completes,
    );
    final updated = await db.productDao.getById(product.id);
    expect(updated!.stock, 5);
    expect(updated.variantsJson, '[]');
  });

  test('upsertProduct parsial (jalur lama) tetap melempar — jangan dipakai untuk stok', () async {
    await db.productDao.insertProduct(ProductsTableCompanion.insert(
      sku: 'SKU-3',
      name: 'Mie Instan',
      stock: const Value(20),
    ));
    final product = await db.productDao.getBySku('SKU-3');

    await expectLater(
      db.productDao.upsertProduct(ProductsTableCompanion(
        id: Value(product!.id),
        stock: const Value(19),
      )),
      throwsA(isA<Exception>()),
    );
  });
}
