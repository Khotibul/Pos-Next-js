import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/product/product_provider.dart';
import '../../providers/purchase/purchase_provider.dart';
import '../../../data/repositories/purchase_repository_impl.dart';
import '../../../domain/entities/purchase.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_widget.dart';

class PurchaseListScreen extends ConsumerWidget {
  const PurchaseListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final purchasesAsync = ref.watch(purchaseListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Pembelian')),
      body: purchasesAsync.when(
        data: (purchases) {
          if (purchases.isEmpty) {
            return EmptyState(
              icon: Icons.add_shopping_cart_outlined,
              title: 'Belum ada pembelian',
              actionLabel: 'Buat Pembelian',
              onAction: () => context.push('/purchases/add'),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(purchaseListProvider),
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: purchases.length,
            itemBuilder: (context, index) {
              final purchase = purchases[index];
              final messenger = ScaffoldMessenger.of(context);
              return Dismissible(
                key: ValueKey('purchase-${purchase.id}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _confirmDelete(context, purchase),
                onDismissed: (_) async {
                  final result = await ref
                      .read(purchaseRepositoryProvider)
                      .deletePurchase(purchase.id);
                  try {
                    ref.invalidate(purchaseListProvider);
                    ref.invalidate(productListProvider);
                    ref.invalidate(productSearchProvider);
                    ref.invalidate(lowStockProductsProvider);
                  } catch (_) {
                    // Layar mungkin sudah ditutup; muat ulang akan dilakukan
                    // saat layar dibuka lagi.
                  }
                  result.fold(
                    (failure) => messenger.showSnackBar(
                        SnackBar(content: Text(failure.message))),
                    (_) => messenger.showSnackBar(
                        const SnackBar(content: Text('Pembelian dihapus'))),
                  );
                },
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.delete,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                      child: Icon(Icons.shopping_cart,
                          color: Theme.of(context).colorScheme.secondary),
                    ),
                    title: Text(purchase.orderNo),
                    subtitle: Text(
                      purchase.supplierName ?? DateFormatter.formatDate(purchase.createdAt),
                    ),
                    trailing: Text(
                      CurrencyFormatter.format(purchase.total),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              );
            },
            ),
          );
        },
        loading: () => const LoadingCard(),
        error: (_, __) => const EmptyState(
          icon: Icons.error_outline,
          title: 'Gagal memuat data',
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/purchases/add'),
        child: const Icon(Icons.add),
      ),
    );
  }
}

Future<bool?> _confirmDelete(BuildContext context, Purchase purchase) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Hapus pembelian?'),
      content: Text(
        'Pembelian ${purchase.orderNo} akan dihapus permanen dan stok '
        'produk dikurangi kembali sesuai item pembelian ini.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Hapus'),
        ),
      ],
    ),
  );
}

