import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/customer/customer_provider.dart';
import '../../../data/repositories/customer_repository_impl.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../domain/entities/customer.dart';

class CustomerListScreen extends ConsumerStatefulWidget {
  const CustomerListScreen({super.key});

  @override
  ConsumerState<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends ConsumerState<CustomerListScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Pencarian disaring di sisi klien: daftar sudah lengkap dari SQLite
  /// (offline-first), jadi tidak perlu memicu sinkronisasi ulang tiap ketikan.
  List<Customer> _filter(List<Customer> customers) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return customers;
    return customers.where((c) {
      return c.name.toLowerCase().contains(q) ||
          (c.phone ?? '').toLowerCase().contains(q) ||
          (c.email ?? '').toLowerCase().contains(q);
    }).toList();
  }

  String _initial(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed[0].toUpperCase();
  }

  String _subtitle(Customer c) {
    final contact = (c.phone != null && c.phone!.isNotEmpty)
        ? c.phone!
        : (c.email ?? '');
    final spend =
        '${CurrencyFormatter.format(c.totalPurchase)} · ${c.purchaseCount} trx';
    return contact.isEmpty ? spend : '$contact · $spend';
  }

  Future<void> _confirmDelete(Customer customer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus pelanggan?'),
        content: Text(
          '"${customer.name}" akan dihapus dari daftar pelanggan. '
          'Pelanggan yang sudah terikat pada transaksi tidak dapat dihapus.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final result = await ref.read(customerRepositoryProvider).deleteCustomer(customer.id);
    if (!mounted) return;
    result.fold(
      (f) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(f.message))),
      (_) {
        ref.invalidate(customerListProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pelanggan "${customer.name}" dihapus')),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customerListProvider);
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('Pelanggan')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Cari nama, telepon, atau email…',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: customersAsync.when(
              data: (customers) {
                final visible = _filter(customers);
                if (visible.isEmpty) {
                  final searching = _query.trim().isNotEmpty;
                  return EmptyState(
                    icon: searching ? Icons.search_off : Icons.people_outline,
                    title: searching
                        ? 'Tidak ada pelanggan yang cocok dengan "$_query"'
                        : 'Belum ada pelanggan',
                    subtitle: searching
                        ? 'Coba kata kunci lain.'
                        : 'Tambahkan pelanggan agar harga grosir & laporan penjualan per pelanggan akurat.',
                    actionLabel: searching ? null : 'Tambah Pelanggan',
                    onAction: searching ? null : () => context.push('/customers/add'),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final customer = visible[index];
                    final trailing = <Widget>[];
                    if (customer.isWholesale) {
                      trailing.add(Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('GROSIR',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.blue)),
                      ));
                    }
                    if (!customer.isActive) {
                      trailing.add(Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outline.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('Nonaktif',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.outline)),
                      ));
                    }
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                          child: Text(
                            _initial(customer.name),
                            style: TextStyle(color: primary),
                          ),
                        ),
                        title: Text(
                          customer.name,
                          style: TextStyle(
                            decoration: customer.isActive ? null : TextDecoration.lineThrough,
                          ),
                        ),
                        subtitle: Text(_subtitle(customer)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (trailing.isNotEmpty)
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: trailing,
                              ),
                            IconButton(
                              tooltip: 'Hapus',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _confirmDelete(customer),
                            ),
                          ],
                        ),
                        onTap: () => context.push('/customers/edit/${customer.id}'),
                      ),
                    );
                  },
                );
              },
              loading: () => const LoadingCard(),
              error: (error, _) => EmptyState(
                icon: Icons.error_outline,
                title: 'Gagal memuat data pelanggan',
                subtitle: '$error',
                actionLabel: 'Coba lagi',
                onAction: () => ref.invalidate(customerListProvider),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/customers/add'),
        child: const Icon(Icons.add),
      ),
    );
  }
}
