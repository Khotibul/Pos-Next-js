import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../core/errors/exceptions.dart';
import '../../core/errors/failures.dart';
import '../../core/network/network_info.dart';
import '../../domain/entities/register_result.dart';
import '../../domain/entities/user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/local/database/app_database.dart';
import '../datasources/local/hive_cache.dart';
import '../datasources/remote/auth_remote_datasource.dart';
import '../models/user_model.dart';

final authRepositoryProvider = Provider<AuthRepositoryImpl>((ref) {
  return AuthRepositoryImpl(
    remoteDataSource: ref.read(authRemoteDataSourceProvider),
    cache: ref.read(hiveCacheProvider),
    database: ref.read(appDatabaseProvider),
    networkInfo: ref.read(networkInfoProvider),
  );
});

class AuthRepositoryImpl implements AuthRepository {
  final AuthRemoteDataSource remoteDataSource;
  final HiveCache cache;
  final AppDatabase database;
  final NetworkInfo networkInfo;

  AuthRepositoryImpl({
    required this.remoteDataSource,
    required this.cache,
    required this.database,
    required this.networkInfo,
  });

  static const String _localTokenPrefix = 'local.';
  bool _isLoggingIn = false;

  @override
  Future<Either<Failure, User>> login(String email, String password) async {
    if (_isLoggingIn) {
      return const Left(ServerFailure(message: 'Login sedang diproses, harap tunggu.'));
    }
    _isLoggingIn = true;
    try {
      final normalizedEmail = email.trim().toLowerCase();
      if (normalizedEmail.isEmpty || password.isEmpty) {
        return const Left(ServerFailure(message: 'Email dan password wajib diisi.'));
      }

      // Cek koneksi cepat (WiFi/cellular) tanpa menunggu probe internet penuh,
      // lalu langsung tembak login ke server agar masuk lebih cepat.
      final connected = await networkInfo.isConnected.timeout(
        const Duration(milliseconds: 800),
        onTimeout: () => false,
      );
      if (!connected) {
        return await _loginLocally(normalizedEmail, password);
      }

      Failure? remoteFailure;
      try {
        // Timeout 8 detik untuk login online agar tidak hang 45s (15+30)
        final result = await remoteDataSource.login(normalizedEmail, password).timeout(
              const Duration(seconds: 8),
              onTimeout: () => throw DioException(requestOptions: RequestOptions(path: '/mobile/auth/login'), type: DioExceptionType.connectionTimeout, error: 'Login timeout 8s'),
            );
        final user = result.user.toEntity();

        // Simpan token & user paralel (50-80ms → 20ms) + cache lokal fire-and-forget
        await Future.wait([
          cache.saveToken(result.token),
          cache.saveUserData(result.user.toJson()),
          cache.saveLastActiveAt(DateTime.now()),
        ]);
        // Jangan blok login success dengan drift upsert (50-120ms) — jalankan background
        // ignore: unawaited_futures
        _cacheLocalCredentials(normalizedEmail, password, user);

        return Right(user);
    } on ServerException catch (e) {
      remoteFailure = ServerFailure(message: e.message, statusCode: e.statusCode);
      if (e.statusCode != 401 && e.statusCode != 404) {
        return Left(remoteFailure);
      }
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      final data = e.response?.data;
      final message = (data is Map && data['message'] is String)
          ? data['message'] as String
          : e.message ?? 'Login gagal';

      if (statusCode != null && statusCode != 401 && statusCode != 404) {
        return Left(ServerFailure(message: message));
      }
      remoteFailure = ServerFailure(message: message);
    } catch (e) {
      remoteFailure = ServerFailure(message: e.toString());
    }

    final localResult = await _loginLocally(normalizedEmail, password);
    // ignore: unawaited_return_in_try_block
    return localResult.fold(
      (localError) => Left(remoteFailure ?? localError),
      (user) => Right(user),
    );
    } finally {
      _isLoggingIn = false;
    }
  }

  Future<Either<Failure, User>> _loginLocally(
    String email,
    String password,
  ) async {
    try {
      final row = await database.userDao.getByEmail(email);
      if (row == null) {
        return const Left(AuthFailure(
          message:
              'Email atau password salah. Akun tidak ditemukan di server maupun perangkat ini.',
        ));
      }
      if (row.isActive == false) {
        return const Left(
          ServerFailure(message: 'Akun ini tidak aktif.', statusCode: 403),
        );
      }
      final hashed = sha256.convert(utf8.encode(password)).toString();
      if (row.passwordHash == null || row.passwordHash != hashed) {
        return const Left(AuthFailure(
          message:
              'Email atau password salah. Akun tidak ditemukan di server maupun perangkat ini.',
        ));
      }

      final user = User(
        id: row.id,
        name: (row.name?.trim().isNotEmpty == true)
            ? row.name!.trim()
            : email.split('@').first,
        email: row.email ?? email,
        avatarUrl: row.image,
        role: (row.role != null && row.role!.trim().isNotEmpty)
            ? row.role!.trim()
            : (row.isSuperAdmin ? 'ADMIN' : 'USER'),
        isActive: row.isActive,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );
      final userModel = UserModel.fromEntity(user);

      await cache.saveToken('$_localTokenPrefix${const Uuid().v4()}');
      await cache.saveUserData(userModel.toJson());
      await cache.saveLastActiveAt(DateTime.now());

      return Right(user);
    } catch (e) {
      return Left(DatabaseFailure(message: 'Login lokal gagal: $e'));
    }
  }

  Future<void> _cacheLocalCredentials(String email, String password, User user) async {
    try {
      final hashed = sha256.convert(utf8.encode(password)).toString();
      await database.userDao.upsertUser(UsersTableCompanion(
        id: Value(user.id),
        email: Value(email),
        name: Value(user.name),
        image: Value(user.avatarUrl),
        passwordHash: Value(hashed),
        role: Value(user.role),
        isActive: const Value(true),
        isSuperAdmin: Value(user.role == 'OWNER' || user.role == 'ADMIN' || email.contains('superadmin')),
        updatedAt: Value(DateTime.now()),
      ));
    } catch (_) {}
  }

  @override
  Future<Either<Failure, RegisterResult>> register({
    required String ownerName,
    required String tenantName,
    required String email,
    String? phone,
    required String password,
  }) async {
    try {
      final normalizedEmail = email.trim().toLowerCase();
      if (normalizedEmail.isEmpty || password.isEmpty) {
        return const Left(ServerFailure(message: 'Email dan password wajib diisi.'));
      }
      final online = await networkInfo.hasInternetAccess
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (!online) {
        return const Left(ServerFailure(
          message: 'Pendaftaran memerlukan koneksi internet. Periksa jaringan Anda.',
          statusCode: 0,
        ));
      }

      final result = await remoteDataSource.register(
        ownerName: ownerName.trim(),
        tenantName: tenantName.trim(),
        email: normalizedEmail,
        phone: phone?.trim(),
        password: password,
      );
      return Right(RegisterResult(
        tenantId: result.tenantId,
        verificationEmailSent: result.verificationEmailSent,
      ));
    } on ServerException catch (e) {
      return Left(ServerFailure(message: e.message, statusCode: e.statusCode));
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = (data is Map && data['message'] is String)
          ? data['message'] as String
          : 'Pendaftaran gagal. Periksa koneksi internet.';
      return Left(ServerFailure(message: message, statusCode: e.response?.statusCode));
    } catch (e) {
      return Left(ServerFailure(message: 'Pendaftaran gagal: $e'));
    }
  }

  @override
  Future<Either<Failure, void>> resendVerification(String email) async {
    try {
      final normalizedEmail = email.trim().toLowerCase();
      if (normalizedEmail.isEmpty) {
        return const Left(ServerFailure(message: 'Email wajib diisi.'));
      }
      await remoteDataSource.resendVerification(normalizedEmail);
      return const Right(null);
    } on ServerException catch (e) {
      return Left(ServerFailure(message: e.message, statusCode: e.statusCode));
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = (data is Map && data['message'] is String)
          ? data['message'] as String
          : 'Gagal mengirim email. Periksa koneksi internet.';
      return Left(ServerFailure(message: message, statusCode: e.response?.statusCode));
    } catch (e) {
      return Left(ServerFailure(message: 'Gagal mengirim email: $e'));
    }
  }

  @override
  Future<Either<Failure, bool>> isEmailVerified(String email) async {
    try {
      final normalizedEmail = email.trim().toLowerCase();
      if (normalizedEmail.isEmpty) {
        return const Left(ServerFailure(message: 'Email wajib diisi.'));
      }
      final verified = await remoteDataSource.isEmailVerified(normalizedEmail);
      return Right(verified);
    } on ServerException catch (e) {
      return Left(ServerFailure(message: e.message, statusCode: e.statusCode));
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = (data is Map && data['message'] is String)
          ? data['message'] as String
          : 'Gagal memeriksa status verifikasi. Periksa koneksi internet.';
      return Left(ServerFailure(message: message, statusCode: e.response?.statusCode));
    } catch (e) {
      return Left(ServerFailure(message: 'Gagal memeriksa status verifikasi: $e'));
    }
  }

  @override
  Future<Either<Failure, void>> logout() async {
    try {
      final token = cache.getToken();
      final isLocalSession =
          token != null && token.startsWith(_localTokenPrefix);
      if (!isLocalSession) {
        try {
          await remoteDataSource.logout();
        } catch (_) {}
      }
      await cache.clearAuth();
      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(message: e.toString()));
    }
  }

  @override
  Future<Either<Failure, User>> getCurrentUser() async {
    try {
      final userData = cache.getUserData();
      if (userData != null) {
        return Right(UserModel.fromJson(userData).toEntity());
      }
      final userModel = await remoteDataSource.getCurrentUser();
      await cache.saveUserData(userModel.toJson());
      return Right(userModel.toEntity());
    } on ServerException catch (e) {
      return Left(ServerFailure(message: e.message, statusCode: e.statusCode));
    } catch (e) {
      return Left(CacheFailure(message: e.toString()));
    }
  }

  @override
  Future<Either<Failure, bool>> isLoggedIn() async {
    try {
      final token = cache.getToken();
      if (token == null || token.isEmpty) return const Right(false);

      // Sesi sliding 1 jam: token masih ada tapi tidak ada aktivitas > 1 jam
      // → sesi hangus, pak cache (token+user) agar app minta login ulang.
      final lastActive = cache.getLastActiveAt();
      if (lastActive != null &&
          DateTime.now().difference(lastActive) > AppConstants.sessionTimeout) {
        await cache.clearAuth();
        return const Right(false);
      }
      // Install lama belum punya lastActiveAt → inisialisasi sekarang.
      if (lastActive == null) {
        await cache.saveLastActiveAt(DateTime.now());
      }
      return const Right(true);
    } catch (e) {
      return const Right(false);
    }
  }

  @override
  Future<void> touchSession() async {
    try {
      if (cache.getToken() != null) {
        await cache.saveLastActiveAt(DateTime.now());
      }
    } catch (_) {}
  }

  @override
  Future<Either<Failure, String?>> getToken() async {
    try {
      return Right(cache.getToken());
    } catch (e) {
      return const Right(null);
    }
  }
}
