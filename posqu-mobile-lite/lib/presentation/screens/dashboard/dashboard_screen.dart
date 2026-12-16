import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/dashboard/dashboard_provider.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/shift/shift_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/responsive_helper.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboardAsync = ref.watch(dashboardProvider);
    final authState = ref.watch(authStateProvider);
    final userName = authState.maybeWhen(
      authenticated: (user) => user.name,
      orElse: () => 'Pengguna',
    );
    final userId = authState.maybeWhen(
      authenticated: (user) => user.id,
      orElse: () => '',
    );
    final userRole = authState.maybeWhen(
      authenticated: (user) => user.role,
      orElse: () => '',
    );
    final shiftAsync =
        userId.isEmpty ? null : ref.watch(activeShiftProvider(userId));
    final shift = shiftAsync?.valueOrNull;
    final data = dashboardAsync.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Sinkronisasi',
            icon: const Icon(Icons.sync_outlined),
            onPressed: () => context.push('/sync'),
          ),
          IconButton(
            tooltip: 'Pengaturan',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Kasir',
        onPressed: () => context.push('/kasir'),
        child: const Icon(Icons.point_of_sale),
      ),
      body: dashboardAsync.isLoading && data == null
          ? const _DashboardSkeleton()
          : LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 840;
                final padding = ResponsiveHelper.pagePadding(context);

                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(dashboardProvider),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1080),
                      child: ListView(
                        padding: padding.copyWith(bottom: 84),
                        children: [
                          _buildGreeting(context, userName, shift, userRole)
                              .animate()
                              .fadeIn(duration: 300.ms)
                              .slideY(begin: 0.04, curve: Curves.easeOut),
                          const SizedBox(height: 12),
                          if (isWide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    children: [
                                      _buildOmzetHero(context, data),
                                      const SizedBox(height: 10),
                                      _buildStatChips(context, data),
                                      const SizedBox(height: 14),
                                      _buildShiftCard(context, shift),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  flex: 4,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _buildSectionTitle(context, 'Menu Cepat'),
                                      const SizedBox(height: 8),
                                      _buildQuickMenu(context),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            _buildOmzetHero(context, data),
                            const SizedBox(height: 10),
                            _buildStatChips(context, data),
                            const SizedBox(height: 16),
                            _buildSectionTitle(context, 'Menu Cepat'),
                            const SizedBox(height: 8),
                            _buildQuickMenu(context),
                            const SizedBox(height: 16),
                            _buildSectionTitle(context, 'Status Toko'),
                            const SizedBox(height: 8),
                            _buildShiftCard(context, shift),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildGreeting(
    BuildContext context,
    String userName,
    dynamic shift,
    String role,
  ) {
    final roleLabel = (role.trim().isEmpty) ? 'USER' : role.trim().toUpperCase();
    final theme = Theme.of(context);
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset(
            'assets/images/logo_launcher.png',
            width: 38,
            height: 38,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 38,
              height: 38,
              color: theme.colorScheme.primaryContainer,
              child: Icon(Icons.storefront_outlined,
                  size: 20, color: theme.colorScheme.primary),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${DateFormatter.getGreeting()},',
                style: theme.textTheme.bodySmall,
              ),
              Text(
                userName,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withOpacity(0.10),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            roleLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            DateFormatter.formatDate(DateTime.now()),
            style: theme.textTheme.labelSmall,
          ),
        ),
      ],
    );
  }

  Widget _buildOmzetHero(BuildContext context, dynamic data) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary,
            theme.colorScheme.tertiary,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withOpacity(0.22),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.trending_up, color: Colors.white70, size: 15),
              const SizedBox(width: 5),
              Text(
                'Omset Hari Ini',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white70,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.receipt_long, size: 12, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      '${data?.todayTransactions ?? 0} trx',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              CurrencyFormatter.format(data?.todaySales ?? 0),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: -0.3,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _heroMiniStat(
                context,
                Icons.inventory_2_outlined,
                '${data?.totalProducts ?? 0} produk',
              ),
              const SizedBox(width: 12),
              _heroMiniStat(
                context,
                Icons.warning_amber_rounded,
                '${data?.lowStockProducts ?? 0} stok menipis',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroMiniStat(BuildContext context, IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.white70),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            color: Colors.white70,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildStatChips(BuildContext context, dynamic data) {
    final theme = Theme.of(context);
    final stats = [
      (
        Icons.monetization_on_outlined,
        'Kas Hari Ini',
        CurrencyFormatter.format(data?.cashInHand ?? 0),
        AppColors.success,
      ),
      (
        Icons.receipt_long_outlined,
        'Transaksi',
        '${data?.todayTransactions ?? 0}',
        AppColors.primary,
      ),
      (
        Icons.warning_amber_rounded,
        'Stok Menipis',
        '${data?.lowStockProducts ?? 0}',
        AppColors.warning,
      ),
    ];

    return Row(
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.dividerColor.withOpacity(0.5), width: 0.6),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(stats[i].$1, size: 14, color: stats[i].$4),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          stats[i].$2,
                          style: theme.textTheme.labelSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      stats[i].$3,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSectionTitle(BuildContext context, String text) {
    return Text(
      text,
      style: Theme.of(context)
          .textTheme
          .titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    );
  }

  Widget _buildQuickMenu(BuildContext context) {
    final theme = Theme.of(context);
    final menus = [
      (Icons.add_shopping_cart, 'Pembelian', const Color(0xFF0D9488), '/purchases'),
      (Icons.assignment_return_outlined, 'Retur', const Color(0xFFEA580C), '/returns'),
      (Icons.people_outline, 'Pelanggan', const Color(0xFF4F46E5), '/customers'),
      (Icons.local_shipping_outlined, 'Supplier', const Color(0xFF7C3AED), '/suppliers'),
      (Icons.category_outlined, 'Kategori', const Color(0xFFDB2777), '/categories'),
      (Icons.assessment_outlined, 'Laporan', const Color(0xFF16A34A), '/reports'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 600
            ? 6
            : constraints.maxWidth >= 420
                ? 3
                : 3;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            mainAxisExtent: 74,
          ),
          itemCount: menus.length,
          itemBuilder: (context, i) {
            final (icon, label, color, route) = menus[i];
            return Material(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: () {
                  HapticFeedback.lightImpact();
                  context.push(route);
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.dividerColor.withOpacity(0.5),
                      width: 0.6,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.11),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(icon, color: color, size: 19),
                      ),
                      const SizedBox(height: 5),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildShiftCard(BuildContext context, dynamic shift) {
    final theme = Theme.of(context);
    final activeColor = shift == null ? Colors.grey : AppColors.success;
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push('/shifts'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.dividerColor.withOpacity(0.5), width: 0.6),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: activeColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(Icons.shield_outlined, size: 18, color: activeColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Shift Kasir',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      shift == null
                          ? 'Belum ada shift aktif'
                          : 'Shift aktif sejak ${DateFormatter.formatTime(shift.openedAt)}',
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.6);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(10)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 10, width: 100, decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(6))),
                    const SizedBox(height: 6),
                    Container(height: 14, width: 140, decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(6))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 112, decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(16))),
          const SizedBox(height: 10),
          Row(
            children: [
              for (int i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 56,
                    decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Container(height: 14, width: 100, decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(6))),
          const SizedBox(height: 8),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.45,
            children: List.generate(
              6,
              (_) => Container(
                decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    ).animate(onPlay: (c) => c.repeat()).shimmer(duration: 1200.ms, color: Colors.white);
  }
}
