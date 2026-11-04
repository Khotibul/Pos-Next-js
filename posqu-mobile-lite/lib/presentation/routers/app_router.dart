import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/role_permissions.dart';
import '../providers/auth/auth_provider.dart';
import '../providers/auth/auth_state.dart';
import '../screens/splash_screen.dart';
import '../screens/login_screen.dart';
import '../screens/register_screen.dart';
import '../screens/register_verify_screen.dart';
import '../screens/main_shell.dart';
import '../screens/more/more_screen.dart';
import '../screens/dashboard/dashboard_screen.dart';
import '../screens/kasir/kasir_screen.dart';
import '../screens/product/product_list_screen.dart';
import '../screens/product/product_form_screen.dart';
import '../screens/category/category_list_screen.dart';
import '../screens/category/category_form_screen.dart';
import '../screens/supplier/supplier_list_screen.dart';
import '../screens/supplier/supplier_form_screen.dart';
import '../screens/customer/customer_list_screen.dart';
import '../screens/customer/customer_form_screen.dart';
import '../screens/purchase/purchase_list_screen.dart';
import '../screens/purchase/purchase_form_screen.dart';
import '../screens/sale/sale_list_screen.dart';
import '../screens/sale/sale_detail_screen.dart';
import '../screens/return/return_list_screen.dart';
import '../screens/return/return_form_screen.dart';
import '../screens/shift/shift_screen.dart';
import '../screens/cash/cash_screen.dart';
import '../screens/report/report_screen.dart';
import '../screens/setting/setting_screen.dart';
import '../screens/setting/printer_setting_screen.dart';
import '../screens/setting/local_users_screen.dart';
import '../screens/sync/sync_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Jangan buat ulang GoRouter setiap status auth berubah (dulu: login →
  // router baru → balik ke splash → error hilang). Cukup refresh redirect.
  final refresh = _AuthRefreshNotifier(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    debugLogDiagnostics: true,
    refreshListenable: refresh,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final location = state.matchedLocation;
      final isAuthRoute =
          location == '/login' || location == '/register' || location.startsWith('/register/');
      final isSplash = location == '/splash';

      if (isSplash) {
        return authState.map(
          initial: (_) => null,
          loading: (_) => null,
          authenticated: (_) => '/dashboard',
          unauthenticated: (_) => '/login',
          error: (_) => '/login',
        );
      }

      final isLoggedIn = authState.maybeWhen(
        authenticated: (_) => true,
        orElse: () => false,
      );

      if (!isLoggedIn && !isAuthRoute) return '/login';
      if (isLoggedIn && isAuthRoute) return '/dashboard';

      // Guard role: tolak akses route di luar hak aktor (role tenant).
      if (isLoggedIn) {
        final role = authState.maybeWhen(
          authenticated: (user) => user.role,
          orElse: () => null,
        );
        final segments = state.matchedLocation.split('/');
        final basePath = segments.length > 1 ? '/${segments[1]}' : '/';
        if (!RolePermissions.canAccessRoute(role, basePath)) {
          return '/dashboard';
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
        routes: [
          GoRoute(
            path: 'verify',
            builder: (context, state) => RegisterVerifyScreen(
              email: state.uri.queryParameters['email'] ?? '',
              emailSent: state.uri.queryParameters['sent'] != '0',
            ),
          ),
        ],
      ),
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/kasir',
            builder: (context, state) => const KasirScreen(),
          ),
          GoRoute(
            path: '/more',
            builder: (context, state) => const MoreScreen(),
          ),
          GoRoute(
            path: '/products',
            builder: (context, state) => const ProductListScreen(),
            routes: [
              GoRoute(
                path: 'add',
                builder: (context, state) => const ProductFormScreen(),
              ),
              GoRoute(
                path: 'edit/:id',
                builder: (context, state) => ProductFormScreen(
                  productId: state.pathParameters['id'] ?? '',
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/categories',
            builder: (context, state) => const CategoryListScreen(),
            routes: [
              GoRoute(
                path: 'add',
                builder: (context, state) => const CategoryFormScreen(),
              ),
              GoRoute(
                path: 'edit/:id',
                builder: (context, state) => CategoryFormScreen(
                  categoryId: state.pathParameters['id'] ?? '',
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/suppliers',
            builder: (context, state) => const SupplierListScreen(),
            routes: [
              GoRoute(
                path: 'add',
                builder: (context, state) => const SupplierFormScreen(),
              ),
              GoRoute(
                path: 'edit/:id',
                builder: (context, state) => SupplierFormScreen(
                  supplierId: state.pathParameters['id'] ?? '',
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/customers',
            builder: (context, state) => const CustomerListScreen(),
            routes: [
              GoRoute(
                path: 'add',
                builder: (context, state) => const CustomerFormScreen(),
              ),
              GoRoute(
                path: 'edit/:id',
                builder: (context, state) => CustomerFormScreen(
                  customerId: state.pathParameters['id'] ?? '',
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/purchases',
            builder: (context, state) => const PurchaseListScreen(),
            routes: [
              GoRoute(
                path: 'add',
                builder: (context, state) => const PurchaseFormScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/sales',
            builder: (context, state) => const SaleListScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) => SaleDetailScreen(
                  saleId: state.pathParameters['id'] ?? '',
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/returns',
            builder: (context, state) => const ReturnListScreen(),
            routes: [
              GoRoute(
                path: 'add',
                builder: (context, state) => const ReturnFormScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/shifts',
            builder: (context, state) => const ShiftScreen(),
          ),
          GoRoute(
            path: '/cash',
            builder: (context, state) => const CashScreen(),
          ),
          GoRoute(
            path: '/reports',
            builder: (context, state) => const ReportScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingScreen(),
            routes: [
              GoRoute(
                path: 'printer',
                builder: (context, state) => const PrinterSettingScreen(),
              ),
              GoRoute(
                path: 'local-users',
                builder: (context, state) => const LocalUsersScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/sync',
            builder: (context, state) => const SyncScreen(),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Text('Halaman tidak ditemukan: ${state.error}'),
      ),
    ),
  );
});

/// Memberi tahu GoRouter agar mengevaluasi ulang redirect setiap status auth
/// berubah, tanpa membuang seluruh instance router/navigasi.
class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier(Ref ref) {
    ref.listen<AuthState>(authStateProvider, (_, __) => notifyListeners());
  }
}
