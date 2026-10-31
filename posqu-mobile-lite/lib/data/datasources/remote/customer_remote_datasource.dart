import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../models/customer_model.dart';

final customerRemoteDataSourceProvider = Provider<CustomerRemoteDataSource>((ref) {
  final dio = ref.read(dioClientProvider).dio;
  return CustomerRemoteDataSource(dio);
});

class CustomerRemoteDataSource {
  final Dio _dio;

  CustomerRemoteDataSource(this._dio);

  /// Ambil daftar pelanggan.
  ///
  /// Server melakukan paginasi **hanya** bila parameter `page` dikirim
  /// (lihat `src/app/api/mobile/customers/route.ts`), dan mengembalikan
  /// maksimal 5000 baris bila tidak. Karena itu [page]/[limit] dibuat
  /// opsional dan **tidak dikirim** secara bawaan — sebelumnya nilai
  /// bawaan `page=1, limit=20` membuat daftar pelanggan terpotong 20 baris
  /// saja di aplikasi.
  Future<List<CustomerModel>> getCustomers({
    String? search,
    int? page,
    int? limit,
  }) async {
    final params = <String, dynamic>{};
    if (page != null) params['page'] = page;
    if (limit != null) params['limit'] = limit;
    if (search != null && search.isNotEmpty) params['search'] = search;

    final response = await _dio.get(ApiConstants.customers, queryParameters: params);
    return (response.data['data'] as List)
        .map((e) => CustomerModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<CustomerModel> createCustomer(Map<String, dynamic> data) async {
    final response = await _dio.post(ApiConstants.customers, data: data);
    return _mergeResponse(data, response.data['data']);
  }

  Future<CustomerModel> updateCustomer(String id, Map<String, dynamic> data) async {
    final response = await _dio.put('${ApiConstants.customers}/$id', data: data);
    return _mergeResponse(data, response.data['data']);
  }

  Future<void> deleteCustomer(String id) async {
    await _dio.delete('${ApiConstants.customers}/$id');
  }

  /// Endpoint POST/PUT `/mobile/customers` hanya mengembalikan `{id, name}`
  /// (bukan objek lengkap). [CustomerModel.fromJson] mewajibkan
  /// `createdAt`/`updatedAt`, sehingga parsing respon mentah selalu gagal
  /// dan baris lokal tercatat permanen "belum tersinkron". Gabungkan respon
  /// dengan data yang dikirim + waktu sekarang sebagai pengganti.
  CustomerModel _mergeResponse(Map<String, dynamic> sent, dynamic body) {
    final merged = <String, dynamic>{...sent};
    if (body is Map) {
      merged.addAll(Map<String, dynamic>.from(body));
    }
    final now = DateTime.now().toIso8601String();
    merged['createdAt'] ??= now;
    merged['updatedAt'] ??= now;
    return CustomerModel.fromJson(merged);
  }
}
