import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../constants/api_constants.dart';
import 'mobile_api_gate.dart';
import '../../presentation/providers/setting/setting_provider.dart';

final dioClientProvider = Provider<DioClient>((ref) {
  final client = DioClient();
  // Sinkron URL efektif (otomatis dari EnvConfig atau manual dari Pengaturan) ke Dio
  // Otomatis: EnvConfig.apiBaseUrl (https://pos-next-js-kohl.vercel.app/api)
  // Manual: Hive settings API_BASE_URL
  void syncEffective() {
    try {
      final effective = ref.read(effectiveApiBaseUrlProvider);
      if (effective.isNotEmpty) client.updateBaseUrl(effective);
    } catch (_) {}
  }

  syncEffective();
  ref.listen<String>(effectiveApiBaseUrlProvider, (prev, next) {
    if (prev != next && next.isNotEmpty) {
      client.updateBaseUrl(next);
      MobileApiGate.reset();
      if (kDebugMode) debugPrint('[Dio] baseUrl efektif: $next (prev: $prev) → reset gate');
    }
  });

  return client;
});

class DioClient {
  late final Dio _dio;
  String? _cachedToken;

  DioClient() {
    _dio = _createDio();
    _preloadToken();
  }

  void _preloadToken() {
    try {
      if (Hive.isBoxOpen('auth')) {
        _cachedToken = Hive.box('auth').get('token') as String?;
      }
    } catch (_) {}
  }

  Dio get dio => _dio;

  Dio _createDio() {
    final dio = Dio(BaseOptions(
      baseUrl: ApiConstants.defaultBaseUrl,
      // Timeout lebih ringkas: gagal cepat > retry otomatis, supaya layar
      // tidak terlihat "menggantung" saat jaringan lambat.
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 45),
      headers: {
        ApiConstants.contentType: ApiConstants.applicationJson,
        'Connection': 'keep-alive',
        'Keep-Alive': 'timeout=60, max=1000',
        'Accept': 'application/json',
      },
      persistentConnection: true,
      followRedirects: true,
      maxRedirects: 5,
    ));

    dio.interceptors.addAll([
      _authInterceptor(),
      _retryInterceptor(dio),
      if (kDebugMode) _loggingInterceptor(),
    ]);

    return dio;
  }

  /// Retry untuk error transient (500/502/503/504/429/timeout) — exponential backoff
  Interceptor _retryInterceptor(Dio dio) {
    return InterceptorsWrapper(
      onError: (error, handler) async {
        final extra = error.requestOptions.extra;
        final retries = (extra['retries'] as int?) ?? 0;
        final status = error.response?.statusCode;
        final shouldRetry = retries < 4 &&
            (error.type == DioExceptionType.connectionTimeout ||
                error.type == DioExceptionType.receiveTimeout ||
                error.type == DioExceptionType.sendTimeout ||
                error.type == DioExceptionType.connectionError ||
                error.type == DioExceptionType.unknown ||
                status == 408 ||
                status == 425 ||
                status == 429 ||
                status == 500 ||
                status == 502 ||
                status == 503 ||
                status == 504);
        if (shouldRetry) {
          final delayMs = (1 << retries) * 500; // 500,1000,2000,4000
          await Future.delayed(Duration(milliseconds: delayMs));
          try {
            error.requestOptions.extra['retries'] = retries + 1;
            final res = await dio.fetch(error.requestOptions);
            return handler.resolve(res);
          } catch (_) {
            return handler.next(error);
          }
        }
        return handler.next(error);
      },
    );
  }

  /// Health check cepat ke pos-next-js-kohl.vercel.app — dipakai NetworkInfo & Sync untuk validasi online nyata
  Future<bool> healthCheck() async {
    try {
      final res = await _dio.get(
        '/health',
        options: Options(
          sendTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 3),
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Probe nyata ke base URL efektif (EnvConfig / URL manual Pengaturan).
  /// Status apa pun < 500 berarti host terjangkau dari jaringan ini (WiFi/Seluler);
  /// timeout/exception = tidak terjangkau → penyebab sinkronisasi "tidak jalan"
  /// bisa langsung dilihat user di layar Sinkronisasi.
  Future<ServerProbe> probeServer() async {
    final stopwatch = Stopwatch()..start();
    try {
      final res = await _dio.get(
        '',
        options: Options(
          validateStatus: (s) => s != null && s < 500,
          sendTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
          // Probe harus cepat: lewati retry interceptor (backoff 4×).
          extra: const {'retries': 4},
        ),
      );
      return ServerProbe(
        ok: true,
        statusCode: res.statusCode,
        millis: stopwatch.elapsedMilliseconds,
        message: 'Terhubung ke server (HTTP ${res.statusCode})',
      );
    } on DioException catch (e) {
      return ServerProbe(
        ok: false,
        statusCode: e.response?.statusCode,
        millis: stopwatch.elapsedMilliseconds,
        message: describeDioError(e),
      );
    } catch (e) {
      return ServerProbe(
        ok: false,
        millis: stopwatch.elapsedMilliseconds,
        message: 'Gagal menghubungi server: $e',
      );
    }
  }

  InterceptorsWrapper _authInterceptor() {
    return InterceptorsWrapper(
      onRequest: (options, handler) async {
        try {
          // Pakai cache memori untuk hindari await Hive per-request (30-120ms → <1ms)
          String? token = _cachedToken;
          if (token == null) {
            final box = Hive.isBoxOpen('auth') ? Hive.box('auth') : await Hive.openBox('auth');
            token = box.get('token') as String?;
            _cachedToken = token;
          }
          if (token != null &&
              options.path != ApiConstants.mobileLogin &&
              options.path != ApiConstants.login &&
              options.path != ApiConstants.mobileGoogleLogin) {
            options.headers[ApiConstants.authorization] = '${ApiConstants.bearer}$token';
          }
        } catch (_) {}
        handler.next(options);
      },
      onError: (error, handler) async {
        final token = error.requestOptions.headers[ApiConstants.authorization] as String? ?? '';
        final isLocalSession = token.startsWith('${ApiConstants.bearer}local.');
        if (error.response?.statusCode == 401 && !isLocalSession) {
          _cachedToken = null;
          try {
            final box = Hive.isBoxOpen('auth') ? Hive.box('auth') : await Hive.openBox('auth');
            await box.delete('token');
          } catch (_) {}
        }
        handler.next(error);
      },
    );
  }

  LogInterceptor _loggingInterceptor() {
    return LogInterceptor(
      requestHeader: false,
      request: true,
      requestBody: false,
      responseHeader: false,
      responseBody: false,
      error: true,
      logPrint: (obj) {
        final text = obj.toString();
        if (text.length > 300) {
          debugPrint('${text.substring(0, 300)}…');
        } else {
          debugPrint(text);
        }
      },
    );
  }

  void updateBaseUrl(String newUrl) {
    _dio.options.baseUrl = newUrl;
  }
}

/// Hasil probe singkat ke server (dipakai layar Sinkronisasi & Tes Koneksi).
class ServerProbe {
  final bool ok;
  final int? statusCode;
  final int millis;
  final String message;

  const ServerProbe({
    required this.ok,
    this.statusCode,
    required this.millis,
    required this.message,
  });
}

/// Ubah DioException jadi pesan penyebab yang bisa dibaca user
/// (dipakai tombol Sinkronisasi & Tes Koneksi, bukan "cek koneksi" generik).
String describeDioError(DioException e) {
  final status = e.response?.statusCode;
  final data = e.response?.data;
  final serverMessage = (data is Map && data['message'] is String)
      ? data['message'] as String
      : null;
  final path = e.requestOptions.path;

  switch (e.type) {
    case DioExceptionType.connectionTimeout:
      return 'Koneksi ke server timeout ($path)';
    case DioExceptionType.transformTimeout:
      return 'Server lambat merespons ($path)';
    case DioExceptionType.sendTimeout:
      return 'Gagal mengirim data ke server ($path)';
    case DioExceptionType.receiveTimeout:
      return 'Server lambat merespons ($path)';
    case DioExceptionType.badCertificate:
      return 'Sertifikat server tidak valid';
    case DioExceptionType.badResponse:
      return serverMessage ?? 'Server merespons error $status ($path)';
    case DioExceptionType.cancel:
      return 'Permintaan dibatalkan';
    case DioExceptionType.connectionError:
      return 'Tidak bisa terhubung ke server — periksa jaringan WiFi/Seluler';
    case DioExceptionType.unknown:
      if (status != null) return serverMessage ?? 'Server merespons $status ($path)';
      return serverMessage ??
          'Gagal terhubung: ${e.message ?? e.error ?? 'jaringan tidak stabil'}';
  }
}
