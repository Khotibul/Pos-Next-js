import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/customer_repository_impl.dart';
import '../../../domain/entities/customer.dart';

/// Daftar pelanggan (offline-first: SQLite lokal + sinkronisasi server).
///
/// Gagal memuat **tidak lagi dipaksa menjadi daftar kosong** — sebelumnya
/// `fold((failure) => [], ...)` membuat layar selalu menampilkan
/// "Belum ada pelanggan" dan menutupi pesan error aslinya.
final customerListProvider = FutureProvider<List<Customer>>((ref) async {
  final repository = ref.read(customerRepositoryProvider);
  final result = await repository.getCustomers();
  return result.fold(
    (failure) => throw Exception(failure.message),
    (customers) => customers,
  );
});
