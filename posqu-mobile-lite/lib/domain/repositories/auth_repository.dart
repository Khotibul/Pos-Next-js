import 'package:dartz/dartz.dart' show Either;

import '../entities/register_result.dart';
import '../entities/user.dart';
import '../../core/errors/failures.dart';

abstract class AuthRepository {
  Future<Either<Failure, User>> login(String email, String password);
  Future<Either<Failure, void>> logout();
  Future<Either<Failure, User>> getCurrentUser();
  Future<Either<Failure, bool>> isLoggedIn();
  Future<Either<Failure, String?>> getToken();

  /// Daftar tenant baru — email verifikasi dikirim otomatis oleh server.
  Future<Either<Failure, RegisterResult>> register({
    required String ownerName,
    required String tenantName,
    required String email,
    String? phone,
    required String password,
  });

  /// Kirim ulang email verifikasi (rate-limited di server).
  Future<Either<Failure, void>> resendVerification(String email);

  /// Cek apakah email sudah diverifikasi (untuk layar tunggu verifikasi).
  Future<Either<Failure, bool>> isEmailVerified(String email);

  /// Perpanjang sesi sliding (panggil saat app aktif / resume dari minimize).
  Future<void> touchSession();
}
