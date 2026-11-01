import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:posqu_mobile_lite/core/constants/app_constants.dart';
import 'package:posqu_mobile_lite/core/network/network_info.dart';
import 'package:posqu_mobile_lite/data/datasources/local/database/app_database.dart';
import 'package:posqu_mobile_lite/data/datasources/local/hive_cache.dart';
import 'package:posqu_mobile_lite/data/datasources/remote/auth_remote_datasource.dart';
import 'package:posqu_mobile_lite/data/repositories/auth_repository_impl.dart';

/// Kontrak sesi login sliding 1 jam:
/// - aktif dalam 1 jam terakhir → sesi hidup, `touchSession()` memperpanjang,
/// - idle > 1 jam → sesi hangus & cache sesi dibersihkan (paksa login ulang),
/// - tanpa token → tidak login.
class _FakeNetwork implements NetworkInfo {
  @override
  Future<bool> get isConnected async => true;

  @override
  Future<bool> get hasInternetAccess async => true;

  @override
  Future<String> get connectionType async => 'Test';

  @override
  Stream<bool> get onConnectivityChanged => const Stream<bool>.empty();
}

class _FakeRemote implements AuthRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('remote tidak boleh dipakai di uji sesi');
}

void main() {
  late Directory tempDir;
  late HiveCache cache;
  late AppDatabase db;
  late AuthRepositoryImpl repository;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('posqu_session');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    cache = HiveCache();
    await cache.init();
    await cache.clearAll();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = AuthRepositoryImpl(
      remoteDataSource: _FakeRemote(),
      cache: cache,
      database: db,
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

  test('tanpa token → sesi tidak login', () async {
    final result = await repository.isLoggedIn();
    expect(result.isRight(), isTrue);
    expect(result.getOrElse(() => false), isFalse);
  });

  test('aktif 30 menit lalu → sesi hidup dan touchSession memperpanjang', () async {
    await cache.saveToken('token-abc');
    await cache.saveLastActiveAt(
        DateTime.now().subtract(const Duration(minutes: 30)));

    final result = await repository.isLoggedIn();
    expect(result.getOrElse(() => false), isTrue,
        reason: 'aktivitas < 1 jam harus tetap login');

    await repository.touchSession();
    final last = cache.getLastActiveAt();
    expect(last, isNotNull);
    expect(DateTime.now().difference(last!), lessThan(const Duration(minutes: 1)),
        reason: 'touchSession harus menulis ulang waktu aktivitas');
    expect(cache.getToken(), 'token-abc');
  });

  test('idle > 1 jam → sesi hangus dan cache sesi dibersihkan', () async {
    await cache.saveToken('token-abc');
    await cache.saveUserData({'id': 'u1'});
    await cache.saveLastActiveAt(
        DateTime.now().subtract(
            AppConstants.sessionTimeout + const Duration(minutes: 1)));

    final result = await repository.isLoggedIn();
    expect(result.getOrElse(() => true), isFalse,
        reason: 'idle > sessionTimeout (1 jam) harus paksa login ulang');
    expect(cache.getToken(), isNull, reason: 'token harus ikut terhapus');
    expect(cache.getLastActiveAt(), isNull);
    expect(cache.getUserData(), isNull);
  });

  test('token tanpa lastActiveAt (install lama) → diinisialisasi & tetap login', () async {
    await cache.saveToken('token-abc');

    final result = await repository.isLoggedIn();
    expect(result.getOrElse(() => false), isTrue);
    expect(cache.getLastActiveAt(), isNotNull,
        reason: 'lastActiveAt lama diisi saat pertama dibaca');
  });
}
