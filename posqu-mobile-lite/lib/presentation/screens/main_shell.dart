import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/responsive_helper.dart';
import '../providers/auth/auth_provider.dart';

class MainShell extends ConsumerWidget {
  final Widget child;

  const MainShell({super.key, required this.child});

  static const List<({String route, IconData icon, IconData selectedIcon, String label})>
      _destinations = [
    (
      route: '/dashboard',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home,
      label: 'Dashboard',
    ),
    (
      route: '/kasir',
      icon: Icons.point_of_sale_outlined,
      selectedIcon: Icons.point_of_sale,
      label: 'Kasir',
    ),
    (
      route: '/sales',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long,
      label: 'Penjualan',
    ),
    (
      route: '/products',
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2,
      label: 'Produk',
    ),
    (
      route: '/more',
      icon: Icons.more_horiz,
      selectedIcon: Icons.more_horiz,
      label: 'Lainnya',
    ),
  ];

  int _currentIndex(
    String location,
    List<({String route, IconData icon, IconData selectedIcon, String label})> destinations,
  ) {
    for (int i = 0; i < destinations.length; i++) {
      if (location == destinations[i].route ||
          location.startsWith('${destinations[i].route}/')) {
        return i;
      }
    }
    return 0;
  }

  void _navigate(
    BuildContext context,
    String location,
    int index,
    List<({String route, IconData icon, IconData selectedIcon, String label})> destinations,
  ) {
    final target = destinations[index].route;
    if (location != target) {
      HapticFeedback.selectionClick();
      context.go(target);
    }
  }

  Widget _buildNavigationBar(
    BuildContext context,
    String location,
    int index,
    List<({String route, IconData icon, IconData selectedIcon, String label})> destinations,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).dividerColor.withOpacity(0.6),
            width: 0.6,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => _navigate(context, location, i, destinations),
          backgroundColor: Colors.transparent,
          elevation: 0,
          destinations: [
            for (final destination in destinations)
              NavigationDestination(
                icon: Icon(destination.icon),
                selectedIcon: Icon(destination.selectedIcon),
                label: destination.label,
                tooltip: destination.label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationRail(
    BuildContext context,
    String location,
    int index,
    List<({String route, IconData icon, IconData selectedIcon, String label})> destinations,
  ) {
    return Container(
      width: 72,
      decoration: const BoxDecoration(
        color: AppColors.sidebar,
        border: Border(right: BorderSide(color: Color(0x1AFFFFFF), width: 0.5)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/images/logo_launcher.png',
                width: 36,
                height: 36,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(height: 36),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.of(context).size.height - 64,
                  ),
                  child: IntrinsicHeight(
                    child: NavigationRail(
                      backgroundColor: Colors.transparent,
                      minWidth: 72,
                      groupAlignment: -0.35,
                      labelType: NavigationRailLabelType.all,
                      selectedIndex: index,
                      onDestinationSelected: (i) =>
                          _navigate(context, location, i, destinations),
                      indicatorColor: AppColors.primaryContainer,
                      selectedIconTheme:
                          const IconThemeData(color: AppColors.primary, size: 21),
                      unselectedIconTheme:
                          const IconThemeData(color: Color(0xFFA5B4FC), size: 21),
                      selectedLabelTextStyle: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                      unselectedLabelTextStyle: const TextStyle(
                        color: Color(0xFF94A3C8),
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                      destinations: [
                        for (final destination in destinations)
                          NavigationRailDestination(
                            icon: Tooltip(
                              message: destination.label,
                              child: Icon(destination.icon),
                            ),
                            selectedIcon: Tooltip(
                              message: destination.label,
                              child: Icon(destination.selectedIcon),
                            ),
                            label: Text(destination.label),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authStateProvider).maybeWhen(
          authenticated: (user) => user.role,
          orElse: () => null,
        );
    final destinations = _destinations
        .where((d) => RolePermissions.canAccessRoute(role, d.route))
        .toList();
    // Fallback minimal agar tab bar tidak kosong sama sekali.
    final effectiveDestinations = destinations.isNotEmpty
        ? destinations
        : _destinations.where((d) => d.route == '/dashboard').toList();

    final location = GoRouterState.of(context).uri.path;
    final index = _currentIndex(location, effectiveDestinations);
    // Jika route aktif disembunyikan dari role → tetap tampilkan tab pertama.
    final safeIndex = index < effectiveDestinations.length ? index : 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final useNavigationRail =
            constraints.maxWidth >= ResponsiveHelper.compactWidthBreakpoint;

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: SafeArea(
            top: false,
            bottom: false,
            child: useNavigationRail
                ? Row(
                    children: [
                      _buildNavigationRail(
                        context,
                        location,
                        safeIndex,
                        effectiveDestinations,
                      ),
                      Expanded(child: child),
                    ],
                  )
                : child,
          ),
          bottomNavigationBar: useNavigationRail
              ? null
              : _buildNavigationBar(context, location, safeIndex, effectiveDestinations),
        );
      },
    );
  }
}
