import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:file_picker/file_picker.dart';

import '../../providers/product/product_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/responsive_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/product_image.dart';
import '../../../data/services/product_excel_service.dart';
import '../../../data/repositories/product_repository_impl.dart';
import '../../../domain/entities/product.dart';

class ProductListScreen extends ConsumerWidget {
  const ProductListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(productListProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Produk'),
        actions: [
          IconButton(
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: 'Import Excel',
            onPressed: () => _importExcel(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Export Excel',
            onPressed: () => _exportExcel(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => showSearch(
              context: context,
              delegate: ProductSearchDelegate(ref),
            ),
          ),
        ],
      ),
      body: productsAsync.when(
        data: (products) {
          if (products.isEmpty) {
            return EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Belum ada produk',
              subtitle: 'Tambahkan produk pertama Anda',
              actionLabel: 'Tambah Produk',
              onAction: () => context.push('/products/add'),
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1024
                  ? 3
                  : constraints.maxWidth >= 700
                      ? 2
                      : 1;
              final padding = ResponsiveHelper.pagePadding(context);
              final sliver = columns == 1
                  ? SliverList.separated(
                      itemCount: products.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, index) =>
                          _ProductTile(product: products[index]),
                    )
                  : SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        mainAxisExtent: 68,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) =>
                            _ProductTile(product: products[index]),
                        childCount: products.length,
                      ),
                    );
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(productListProvider),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                                padding.left, 6, padding.right, 6),
                            child: Row(
                              children: [
                                Text(
                                  '${products.length} produk',
                                  style: Theme.of(context).textTheme.labelMedium,
                                ),
                                const Spacer(),
                                Icon(Icons.sort,
                                    size: 14,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                                const SizedBox(width: 3),
                                Text(
                                  'Nama',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                              padding.left, 0, padding.right, 76),
                          sliver: sliver,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
        loading: () => const LoadingCard(),
        error: (_, __) => const EmptyState(
          icon: Icons.error_outline,
          title: 'Gagal memuat data',
        ),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Tambah Produk',
        onPressed: () => context.push('/products/add'),
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _exportExcel(BuildContext context, WidgetRef ref) async {
    final productsAsync = ref.read(productListProvider);
    final products = productsAsync.valueOrNull;
    if (products == null || products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak ada produk untuk di-export')),
      );
      return;
    }
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mengekspor produk...')),
      );
      final path = await exportProductsToExcel(products);
      await shareProductExcel(path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export ${products.length} produk berhasil')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal export: $e')),
        );
      }
    }
  }

  Future<void> _importExcel(BuildContext context, WidgetRef ref) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
      );
      if (result == null || result.files.isEmpty) return;

      final filePath = result.files.single.path;
      if (filePath == null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('File tidak valid')),
          );
        }
        return;
      }

      // Ambil SKU existing untuk cek duplikat
      final existingProducts = ref.read(productListProvider).valueOrNull ?? [];
      final existingBySku = {
        for (final p in existingProducts) p.sku: p,
      };

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Membaca file Excel...')),
        );
      }

      final imported = await importProductsFromExcel(
        filePath,
        existingBySku: existingBySku,
      );

      if (imported.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Tidak ada produk baru ditemukan (duplikat SKU atau data kosong)')),
          );
        }
        return;
      }

      // Tampilkan dialog konfirmasi
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import Produk'),
          content: Text('Import ${imported.length} produk baru?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
          ],
        ),
      );

      if (confirmed != true) return;

      // Simpan semua produk lokal dalam satu batch; push ke server di
      // latar belakang oleh repository (tidak menunggu satu per satu).
      final repository = ref.read(productRepositoryProvider);
      final importResult = await repository.importProducts(imported);
      final success = importResult.getOrElse(() => 0);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import berhasil: $success/${imported.length} produk')),
        );
        ref.invalidate(productListProvider);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal import: $e')),
        );
      }
    }
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;

  const _ProductTile({required this.product});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push('/products/edit/${product.id}'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.dividerColor.withOpacity(0.55),
              width: 0.6,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ProductImageThumb(url: product.imageUrl, size: 44),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${product.sku}  •  Stok ${product.stock} ${product.unit}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (product.wholesalePrice > 0 && product.wholesaleMinQty > 0)
                      Text(
                        'Grosir ${CurrencyFormatter.format(product.wholesalePrice)} (min ${product.wholesaleMinQty})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(color: primary),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyFormatter.format(product.sellingPrice),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (product.isLowStock)
                    Container(
                      margin: const EdgeInsets.only(top: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: AppColors.warningContainer,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Text(
                        'Menipis',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.warning,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProductSearchDelegate extends SearchDelegate<Product?> {
  final WidgetRef ref;

  ProductSearchDelegate(this.ref);

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () => query = '',
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildList(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildList(context);

  Widget _buildList(BuildContext context) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return const Center(child: Text('Cari produk berdasarkan nama, SKU, atau barcode'));
    }
    final productsAsync = ref.watch(productListProvider);
    return productsAsync.when(
      data: (products) {
        final results = products.where((p) {
          if (p.name.toLowerCase().contains(q)) return true;
          if (p.sku.toLowerCase().contains(q)) return true;
          if ((p.barcode ?? '').toLowerCase().contains(q)) return true;
          for (final v in p.variants) {
            if (v.name.toLowerCase().contains(q)) return true;
            if (v.sku.toLowerCase().contains(q)) return true;
            if ((v.barcode ?? '').toLowerCase().contains(q)) return true;
          }
          return false;
        }).toList();
        if (results.isEmpty) {
          return const Center(child: Text('Produk tidak ditemukan'));
        }
        return ListView.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            final product = results[index];
            return ListTile(
              leading: ProductImageThumb(url: product.imageUrl, size: 40),
              title: Text(product.name),
              subtitle: Text('${product.sku} | Stok: ${product.stock} ${product.unit}'),
              trailing: Text(CurrencyFormatter.format(product.sellingPrice)),
              onTap: () {
                close(context, product);
                context.push('/products/edit/${product.id}');
              },
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const Center(child: Text('Gagal memuat produk')),
    );
  }
}

