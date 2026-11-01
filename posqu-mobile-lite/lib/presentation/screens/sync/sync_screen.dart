import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/plan/plan_provider.dart';
import '../../providers/sync/sync_provider.dart';
import '../../providers/product/product_provider.dart';
import '../../providers/sale/sale_provider.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/network_info.dart';
import '../../../core/utils/date_formatter.dart';

/// Tes koneksi nyata dari jaringan yang sedang dipakai (WiFi/Seluler):
/// jenis jaringan + probe server + status paket langganan. Tujuannya supaya
/// user bisa MEMBUKTIKAN sendiri apakah sinkron bisa jalan di WiFi provider.
Future<void> _runConnectionTest(WidgetRef ref) async {
  // Kalau layar tertutup sebelum hasil keluar, ref.read pada elemen yang sudah
  // dibuang akan melempar — tangkap dan abaikan.
  try {
    ref.read(connectionTestProvider.notifier).state = 'Menguji koneksi...';
    final network = ref.read(networkInfoProvider);
    final type = await network.connectionType;
    final link = await network.isConnected;
    final probe = await ref.read(dioClientProvider).probeServer();
    final planAsync = ref.read(tenantPlanProvider);

    final String planLine;
    if (planAsync.isLoading) {
      planLine = 'masih dimuat...';
    } else if (planAsync.hasError) {
      planLine = 'gagal dimuat';
    } else if (planAsync.valueOrNull == null) {
      planLine = 'belum termuat';
    } else {
      final plan = planAsync.valueOrNull!;
      planLine = plan.canSync
          ? '${plan.planName} — sinkron aktif'
          : '${plan.planName} — sinkron nonaktif';
    }

    ref.read(connectionTestProvider.notifier).state =
        'Jaringan: $type  •  Link: ${link ? 'tersambung' : 'putus'}\n'
        'Server: ${probe.message}  (${probe.millis} ms)\n'
        'Paket: $planLine';
  } catch (_) {
    // Layar sudah ditutup saat hasil keluar — abaikan.
  }
}

class SyncScreen extends ConsumerWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncStatusAsync = ref.watch(syncStatusProvider);
    final syncActions = ref.read(syncActionProvider);
    final canSync = ref.watch(canSyncProvider);
    final planAsync = ref.watch(tenantPlanProvider);
    final plan = planAsync.valueOrNull;
    final syncError = ref.watch(syncErrorProvider);
    final connectionTest = ref.watch(connectionTestProvider);

    // Paket sudah jelas (Starter/Free) → banner upgrade. Paket BELUM termuat
    // (fetch gagal saat offline — biang "sync mati walau online") → tombol
    // tetap aktif supaya bisa dicoba ulang, dan jangan bilang "Free".
    final planLoaded = plan != null && !planAsync.isLoading && !planAsync.hasError;
    final showUpgradeBanner = !canSync && planLoaded;
    final showPlanPendingBanner = !canSync && !planLoaded;
    final canTapSync = canSync || !planLoaded;

    return Scaffold(
      appBar: AppBar(title: const Text('Sinkronisasi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withOpacity(0.5),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.sync,
                      size: 44,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Sinkronisasi Data',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Data offline otomatis terkirim saat online;\n'
                    'data server ditarik ke perangkat.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  if (showUpgradeBanner)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.red.shade700, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        children: [
                          const Icon(Icons.workspace_premium, color: Colors.white, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Paket ${plan.planName} (Free) — sinkronisasi PostgreSQL nonaktif. Upgrade ke Pro/Enterprise di website super-admin untuk aktifkan database & sync.',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (showPlanPendingBanner)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.amber.shade700, borderRadius: BorderRadius.circular(12)),
                      child: const Row(
                        children: [
                          Icon(Icons.hourglass_top, color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Status paket belum terbit dari server. Sinkronisasi dicoba ulang otomatis — tekan tombol di bawah untuk mencoba sekarang.',
                              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!canSync) const SizedBox(height: 12),
                  const SizedBox(height: 18),
                  syncStatusAsync.when(
                    data: (status) => Column(
                      children: [
                        _StatusChip(
                          icon: Icons.receipt_long_outlined,
                          label: 'Penjualan belum terkirim',
                          value: '${status.pendingSales}',
                          color: status.pendingSales > 0
                              ? Colors.orange
                              : Colors.green,
                        ),
                        const SizedBox(height: 8),
                        _StatusChip(
                          icon: Icons.inventory_2_outlined,
                          label: 'Produk belum terkirim',
                          value: '${status.pendingProducts}',
                          color: status.pendingProducts > 0
                              ? Colors.orange
                              : Colors.green,
                        ),
                        const SizedBox(height: 8),
                        _StatusChip(
                          icon: Icons.category_outlined,
                          label: 'Kategori belum terkirim',
                          value: '${status.pendingCategories}',
                          color: status.pendingCategories > 0
                              ? Colors.orange
                              : Colors.green,
                        ),
                        const SizedBox(height: 8),
                        _StatusChip(
                          icon: Icons.people_outline,
                          label: 'Pelanggan belum terkirim',
                          value: '${status.pendingCustomers}',
                          color: status.pendingCustomers > 0
                              ? Colors.orange
                              : Colors.green,
                        ),
                        const SizedBox(height: 8),
                        _StatusChip(
                          icon: Icons.local_shipping_outlined,
                          label: 'Supplier belum terkirim',
                          value: '${status.pendingSuppliers}',
                          color: status.pendingSuppliers > 0
                              ? Colors.orange
                              : Colors.green,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.history,
                                size: 14,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                            const SizedBox(width: 6),
                            Text(
                              status.lastSync == null
                                  ? 'Belum pernah sinkronisasi'
                                  : 'Terakhir: ${DateFormatter.formatDateTime(status.lastSync!)}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    loading: () => const CircularProgressIndicator(),
                    error: (_, __) => const Text('Gagal memuat status'),
                  ),
                  const SizedBox(height: 22),
                  FilledButton.icon(
                    onPressed: !canTapSync
                        ? null
                        : () async {
                            final success = await syncActions.syncNow();
                            if (context.mounted) {
                              final error = ref.read(syncErrorProvider);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(success
                                      ? (error != null
                                          ? 'Sinkronisasi selesai, tapi ada data gagal terkirim'
                                          : 'Sinkronisasi selesai')
                                      : (error ?? 'Sinkronisasi gagal — periksa koneksi')),
                                ),
                              );
                              ref.invalidate(syncStatusProvider);
                              ref.invalidate(productListProvider);
                              ref.invalidate(saleListProvider);
                            }
                          },
                    icon: const Icon(Icons.sync),
                    label: Text(canTapSync
                        ? 'Sinkronisasi Sekarang'
                        : 'Upgrade untuk Sinkronisasi'),
                  ),
                  // Penyebab sinkron tidak jalan/gagal (terakhir) — supaya tidak
                  // lagi "periksa koneksi" tanpa tahu apa yang salah.
                  if (syncError != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline,
                              color: Colors.red.shade700, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              syncError,
                              style: TextStyle(
                                color: Colors.red.shade800,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _runConnectionTest(ref),
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text('Tes Koneksi ke Server'),
                  ),
                  if (connectionTest != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        connectionTest,
                        style: const TextStyle(
                            fontSize: 12, fontFamily: 'monospace', height: 1.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('Informasi',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          )),
                ),
                const ListTile(
                  dense: true,
                  leading: Icon(Icons.cloud_upload_outlined),
                  title: Text('Transaksi & data offline otomatis terkirim saat online'),
                ),
                const ListTile(
                  dense: true,
                  leading: Icon(Icons.cloud_download_outlined),
                  title: Text('Produk, stok, dan penjualan dari website ditarik otomatis'),
                ),
                const ListTile(
                  dense: true,
                  leading: Icon(Icons.wifi),
                  title: Text('Pastikan koneksi internet stabil saat sinkronisasi'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatusChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          const Spacer(),
          Text(value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: color,
                  )),
        ],
      ),
    );
  }
}
