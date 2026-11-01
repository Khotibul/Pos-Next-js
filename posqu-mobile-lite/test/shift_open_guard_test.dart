import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/core/network/network_info.dart';
import 'package:posqu_mobile_lite/data/datasources/local/database/app_database.dart';
import 'package:posqu_mobile_lite/data/datasources/remote/shift_remote_datasource.dart';
import 'package:posqu_mobile_lite/data/repositories/cashier_shift_repository_impl.dart';
import 'package:posqu_mobile_lite/domain/entities/cashier_shift.dart';

/// Kontrak buka shift (perangkat):
/// - satu perangkat hanya boleh punya satu shift terbuka — buka kedua DITOLAK,
/// - duplikat shift OPEN sisa bug lama dibersihkan otomatis (riwayat rapi),
/// - membaca shift aktif/riwayat tidak crash walau data lama dobel.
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

class _FakeRemote implements ShiftRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('remote tidak dipakai (offline) di uji ini');
}

CashierShift _shift(String id, String cashierId, {DateTime? openedAt}) {
  final now = openedAt ?? DateTime.now();
  return CashierShift(
    id: id,
    cashierId: cashierId,
    openedAt: now,
    createdAt: now,
    updatedAt: now,
    openingCash: 100000,
  );
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late CashierShiftRepositoryImpl repository;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_shift_guard');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = CashierShiftRepositoryImpl(
      database: db,
      remoteDataSource: _FakeRemote(),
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

  test('buka shift kedua saat masih ada shift aktif DITOLAK dengan pesan jelas', () async {
    final first = await repository.openShift(_shift('s1', 'c1'));
    expect(first.isRight(), isTrue, reason: 'shift pertama harus terbuka');

    final second = await repository.openShift(_shift('s2', 'c1'));
    expect(second.isLeft(), isTrue, reason: 'shift kedua harus ditolak');
    final message = second.fold((f) => f.message, (_) => '');
    expect(message, contains('Tutup shift aktif'),
        reason: 'pesan harus menyuruh menutup shift dulu');

    final rows = await db.cashierShiftDao.getOpenShifts();
    expect(rows.length, 1, reason: 'hanya satu shift yang boleh terbuka');
    expect(rows.first.id, 's1');
  });

  test('shift kasir lain yang terbuka juga menghalangi buka shift di perangkat', () async {
    await repository.openShift(_shift('s1', 'c1'));

    final other = await repository.openShift(_shift('s2', 'c2'));
    expect(other.isLeft(), isTrue);
    expect(other.fold((f) => f.message, (_) => ''), contains('shift kasir lain'));

    expect((await db.cashierShiftDao.getOpenShifts()).length, 1);
  });

  test('duplikat OPEN lama ditutup otomatis & getActiveShift ambil yang terbaru', () async {
    // Simulasi data lama yang dobel (bug sebelum perbaikan).
    final now = DateTime.now();
    await db.cashierShiftDao.insertShift(CashierShiftsTableCompanion(
      id: const Value('dup-old'),
      cashierId: const Value('c1'),
      openedAt: Value(now.subtract(const Duration(hours: 2))),
      status: const Value('OPEN'),
      openingCash: const Value(0),
    ));
    await db.cashierShiftDao.insertShift(CashierShiftsTableCompanion(
      id: const Value('dup-new'),
      cashierId: const Value('c1'),
      openedAt: Value(now),
      status: const Value('OPEN'),
      openingCash: const Value(0),
    ));

    // Riwayat terbaru dulu: getActiveShift harus mengembalikan dup-new tanpa crash.
    final active = await repository.getActiveShift('c1');
    expect(active.isRight(), isTrue, reason: 'dua baris OPEN dulu bikin StateError');
    expect(active.getOrElse(() => _shift('x', 'x')).id, 'dup-new');

    // getShifts membersihkan duplikat: hanya dup-new yang masih OPEN.
    final history = await repository.getShifts();
    expect(history.isRight(), isTrue);
    final open = history.getOrElse(() => []).where((s) => s.status == 'OPEN');
    expect(open.map((s) => s.id).toList(), ['dup-new'],
        reason: 'duplikat lama harus ditutup otomatis');

    final cleaned = await db.cashierShiftDao.getById('dup-old');
    expect(cleaned!.status, 'CLOSED');
    expect(cleaned.closedAt, isNotNull);
    expect(cleaned.closeNote, contains('shift ganda'));
    expect(cleaned.isSynced, isFalse, reason: 'hasil bersih-bersih harus ikut disync');
  });

  test('setelah shift aktif ditutup, buka shift baru kembali diperbolehkan', () async {
    await repository.openShift(_shift('s1', 'c1'));
    expect((await repository.openShift(_shift('s2', 'c1'))).isLeft(), isTrue);

    await db.cashierShiftDao.updateShift(const CashierShiftsTableCompanion(
      id: Value('s1'),
      status: Value('CLOSED'),
    ));

    final again = await repository.openShift(_shift('s3', 'c1'));
    expect(again.isRight(), isTrue, reason: 'setelah ditutup harus bisa buka lagi');
    expect((await db.cashierShiftDao.getOpenShifts()).single.id, 's3');
  });

  test('getOpenShifts: semua shift OPEN terlihat (lintas akun) & duplikat dibersihkan', () async {
    final now = DateTime.now();
    Future<void> insert(String id, String cashierId, DateTime openedAt) {
      return db.cashierShiftDao.insertShift(CashierShiftsTableCompanion(
        id: Value(id),
        cashierId: Value(cashierId),
        openedAt: Value(openedAt),
        status: const Value('OPEN'),
        openingCash: const Value(0),
      ));
    }

    await insert('dup-old', 'c1', now.subtract(const Duration(hours: 3)));
    await insert('dup-new', 'c1', now.subtract(const Duration(hours: 1)));
    await insert('foreign-1', 'c9', now.subtract(const Duration(minutes: 30)));

    final open = (await repository.getOpenShifts()).getOrElse(() => []);
    expect(open.map((s) => s.id).toList(), ['foreign-1', 'dup-new'],
        reason: 'dupe c1 ditutup; sisa OPEN lintas akun tetap tampil untuk dikelola');
    expect(open.every((s) => s.status == 'OPEN'), isTrue);
    expect((await db.cashierShiftDao.getById('dup-old'))!.status, 'CLOSED');
  });

  test('shift milik kasir lain bisa ditutup lewat kelola → daftar OPEN kosong', () async {
    await db.cashierShiftDao.insertShift(CashierShiftsTableCompanion(
      id: const Value('foreign-1'),
      cashierId: const Value('c9'),
      openedAt: Value(DateTime.now().subtract(const Duration(hours: 5))),
      status: const Value('OPEN'),
      openingCash: const Value(0),
    ));

    // Penghalang buka shift: masih ada OPEN.
    expect((await repository.openShift(_shift('s1', 'c1'))).isLeft(), isTrue);

    final open = (await repository.getOpenShifts()).getOrElse(() => []);
    expect(open.single.id, 'foreign-1');

    // Tutup dari layar kelola (dialog tutup shift memakai jalur ini).
    final target = open.first.copyWith(
      status: 'CLOSED',
      closedAt: DateTime.now(),
      cashCounted: open.first.expectedBalance,
    );
    final closed = await repository.closeShift(target);
    expect(closed.isRight(), isTrue);

    expect((await repository.getOpenShifts()).getOrElse(() => open).isEmpty,
        isTrue, reason: 'setelah ditutup, daftar shift terbuka harus kosong');

    // Sekarang buka shift lagi diperbolehkan.
    final again = await repository.openShift(_shift('s1', 'c1'));
    expect(again.isRight(), isTrue);
  });
}
