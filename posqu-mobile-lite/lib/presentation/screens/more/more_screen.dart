import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/role_permissions.dart';
import '../../../core/utils/responsive_helper.dart';
import '../../providers/auth/auth_provider.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  static const List<({String route, IconData icon, String title, String subtitle, Color color})>
      _items = [
    (
      route: '/reports',
      icon: Icons.assessment_outlined,
      title: 'Laporan',
      subtitle: 'Ringkasan penjualan & produk terlaris',
      color: Color(0xFF16A34A),
    ),
    (
      route: '/shifts',
      icon: Icons.shield_outlined,
      title: 'Shift Kasir',
      subtitle: 'Buka/tutup shift dan riwayat shift',
      color: Color(0xFF0D9488),
    ),
    (
      route: '/cash',
      icon: Icons.monetization_on_outlined,
      title: 'Kas',
      subtitle: 'Catat uang masuk & keluar',
      color: Color(0xFF059669),
    ),
    (
      route: '/purchases',
      icon: Icons.add_shopping_cart,
      title: 'Pembelian',
      subtitle: 'Riwayat pembelian stok dari supplier',
      color: Color(0xFF0D9488),
    ),
    (
      route: '/returns',
      icon: Icons.assignment_return_outlined,
      title: 'Retur',
      subtitle: 'Retur penjualan & pembelian',
      color: Color(0xFFEA580C),
    ),
    (
      route: '/customers',
      icon: Icons.people_outline,
      title: 'Pelanggan',
      subtitle: 'Kelola data pelanggan',
      color: Color(0xFF4F46E5),
    ),
    (
      route: '/suppliers',
      icon: Icons.local_shipping_outlined,
      title: 'Supplier',
      subtitle: 'Kelola data supplier',
      color: Color(0xFF7C3AED),
    ),
    (
      route: '/categories',
      icon: Icons.category_outlined,
      title: 'Kategori',
      subtitle: 'Kelola kategori produk',
      color: Color(0xFFDB2777),
    ),
    (
      route: '/settings',
      icon: Icons.settings_outlined,
      title: 'Pengaturan',
      subtitle: 'Printer, API, dan tampilan aplikasi',
      color: Color(0xFF475569),
    ),
    (
      route: '/sync',
      icon: Icons.sync_outlined,
      title: 'Sinkronisasi',
      subtitle: 'Status sinkronisasi data ke server',
      color: Color(0xFF2563EB),
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authStateProvider).maybeWhen(
          authenticated: (user) => user.role,
          orElse: () => null,
        );
    final items = _items
        .where((item) => RolePermissions.canAccessRoute(role, item.route))
        .toList();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lainnya'),
        automaticallyImplyLeading: false,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 1024
              ? 4
              : constraints.maxWidth >= 600
                  ? 3
                  : 2;
          return RefreshIndicator(
            onRefresh: () async {},
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: GridView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: ResponsiveHelper.pagePadding(context),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    mainAxisExtent: 86,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Material(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          context.push(item.route);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: theme.dividerColor.withOpacity(0.5),
                              width: 0.6,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: item.color.withOpacity(0.11),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(item.icon,
                                    color: item.color, size: 19),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(fontWeight: FontWeight.w700),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      item.subtitle,
                                      style: theme.textTheme.labelSmall,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
