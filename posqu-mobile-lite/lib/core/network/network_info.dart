import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/env_config.dart';

final networkInfoProvider = Provider<NetworkInfo>((ref) {
  return NetworkInfoImpl(Connectivity());
});

abstract class NetworkInfo {
  Future<bool> get isConnected;
  Future<bool> get hasInternetAccess;

  /// Jenis jaringan aktif untuk ditampilkan user: 'WiFi', 'Seluler', 'Ethernet',
  /// 'VPN', 'Bluetooth', atau 'Tidak ada jaringan'.
  Future<String> get connectionType;
  Stream<bool> get onConnectivityChanged;
}

class NetworkInfoImpl implements NetworkInfo {
  final Connectivity _connectivity;

  NetworkInfoImpl(this._connectivity);

  /// Host umum dipakai sebagai cadangan kalau server API sendiri tidak terjangkau.
  static const _fallbackHosts = ['www.gstatic.com', 'cloudflare.com'];

  @override
  Future<bool> get isConnected async {
    try {
      final result = await _connectivity.checkConnectivity();
      return _hasConnection(result);
    } catch (_) {
      return false;
    }
  }

  @override
  /// Cek internet NYATA untuk login — mencegah false-online WiFi yang link-nya
  /// terpasang tapi tidak ada akses internet (portal/hotspot/ISP bermasalah).
  ///
  /// Urutan (cepat → cadangan):
  /// 1. Probe HTTPS ke server API sendiri (status apa pun = host terjangkau).
  /// 2. DNS lookup host umum.
  /// 3. TCP port 443 (port 53/DNS sering diblokir portal WiFi — jangan diandalkan).
  Future<bool> get hasInternetAccess async {
    if (!await isConnected) return false;

    if (await _probeApi()) return true;

    for (final host in _fallbackHosts) {
      try {
        final lookup =
            await InternetAddress.lookup(host).timeout(const Duration(seconds: 3));
        if (lookup.isNotEmpty && lookup.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {
        continue;
      }
    }

    try {
      final socket = await Socket.connect('1.1.1.1', 443,
          timeout: const Duration(seconds: 3));
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Probe HTTP(S) singkat ke API_BASE_URL. Status apa pun (200/404/405)
  /// berarti server terjangkau dari jaringan ini; timeout/exception = gagal.
  Future<bool> _probeApi() async {
    Uri? uri;
    try {
      uri = Uri.parse(EnvConfig.apiBaseUrl).replace(path: '/');
    } catch (_) {
      return false;
    }
    if (uri.host.isEmpty) return false;

    try {
      // Budget ketat (~2 dtk) — pemanggil (login) membungkus hasInternetAccess
      // dengan timeout 4 dtk, dan ada fallback DNS setelah ini.
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
      try {
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 2));
        final response = await request
            .close()
            .timeout(const Duration(seconds: 2));
        await response.drain<void>().timeout(const Duration(seconds: 1));
        return response.statusCode > 0;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String> get connectionType async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (results.contains(ConnectivityResult.wifi)) return 'WiFi';
      if (results.contains(ConnectivityResult.ethernet)) return 'Ethernet';
      if (results.contains(ConnectivityResult.vpn)) return 'VPN';
      if (results.contains(ConnectivityResult.mobile)) return 'Seluler';
      if (results.contains(ConnectivityResult.bluetooth)) return 'Bluetooth';
      return 'Tidak ada jaringan';
    } catch (_) {
      return 'Tidak diketahui';
    }
  }

  @override
  Stream<bool> get onConnectivityChanged {
    return _connectivity.onConnectivityChanged
        .map(_hasConnection)
        .distinct();
  }

  bool _hasConnection(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any((result) => result != ConnectivityResult.none);
  }
}
