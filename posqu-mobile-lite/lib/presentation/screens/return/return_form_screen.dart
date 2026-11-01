import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/currency_formatter.dart';
import '../../../data/repositories/return_repository_impl.dart';
import '../../../data/repositories/sale_repository_impl.dart';
import '../../../domain/entities/product.dart';
import '../../../domain/entities/return.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/product/product_provider.dart';
import '../../providers/return/return_provider.dart';

class ReturnFormScreen extends ConsumerStatefulWidget {
  const ReturnFormScreen({super.key});

  @override
  ConsumerState<ReturnFormScreen> createState() => _ReturnFormScreenState();
}

/// Satu baris item retur (dipilih dari katalog produk lokal).
class _ReturnLine {
  _ReturnLine({
    required this.productId,
    required this.name,
    required this.sku,
    required this.price,
    required this.stock,
    required this.qty,
  });

  final String productId;
  final String name;
  final String sku;
  final double price;
  final int stock;
  int qty;
}

class _ReturnFormScreenState extends ConsumerState<ReturnFormScreen> {
  String _returnType = 'sale';
  final _reasonController = TextEditingController();
  final _refController = TextEditingController();
  final List<_ReturnLine> _lines = [];
  bool _saving = false;

  @override
  void dispose() {
    _reasonController.dispose();
    _refController.dispose();
    super.dispose();
  }

  double get _total =>
      _lines.fold<double>(0, (sum, line) => sum + line.price * line.qty);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Retur Baru')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                    value: 'sale',
                    label: Text('Retur Jual'),
                    icon: Icon(Icons.sell)),
                ButtonSegment(
                    value: 'purchase',
                    label: Text('Retur Beli'),
                    icon: Icon(Icons.shopping_cart)),
              ],
              selected: {_returnType},
              onSelectionChanged: (v) => setState(() => _returnType = v.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _refController,
              decoration: const InputDecoration(
                labelText: 'No. Referensi (Invoice)',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _reasonController,
              decoration: const InputDecoration(
                labelText: 'Alasan Retur',
                prefixIcon: Icon(Icons.report_problem),
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 16),
            _buildItemsCard(context),
            if (_lines.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Total',
                      style: Theme.of(context).textTheme.titleSmall),
                  Text(
                    CurrencyFormatter.format(_total),
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 32),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Simpan Retur'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Item (${_lines.length})',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold)),
                ),
                TextButton.icon(
                  onPressed: _pickProduct,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Tambah Item'),
                ),
              ],
            ),
            const Divider(),
            if (_lines.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(Icons.inventory_2_outlined,
                          size: 32, color: Colors.grey),
                      SizedBox(height: 8),
                      Text('Belum ada item',
                          style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
            for (final line in _lines) _buildLineTile(line),
          ],
        ),
      ),
    );
  }

  Widget _buildLineTile(_ReturnLine line) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(line.name,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          '${line.sku} • ${CurrencyFormatter.format(line.price)} × ${line.qty}'),
      onTap: () => _editQty(line),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            CurrencyFormatter.format(line.price * line.qty),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          IconButton(
            onPressed: () => _editQty(line),
            icon: const Icon(Icons.edit_outlined, size: 20),
            tooltip: 'Ubah jumlah',
          ),
          IconButton(
            onPressed: () => setState(() => _lines.remove(line)),
            icon: const Icon(Icons.delete_outline, size: 20),
            tooltip: 'Hapus item',
          ),
        ],
      ),
    );
  }

  Future<void> _pickProduct() async {
    final List<Product> products;
    try {
      products = await ref.read(productListProvider.future);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal memuat daftar produk')),
      );
      return;
    }
    if (!mounted) return;

    var query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = query.trim().toLowerCase();
            final filtered = q.isEmpty
                ? products
                : products
                    .where((p) =>
                        p.name.toLowerCase().contains(q) ||
                        p.sku.toLowerCase().contains(q) ||
                        (p.barcode ?? '').toLowerCase().contains(q))
                    .toList();
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Cari produk (nama / SKU / barcode)',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text('Produk tidak ditemukan'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (itemCtx, index) {
                              final p = filtered[index];
                              return ListTile(
                                title: Text(p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                subtitle:
                                    Text('${p.sku} • Stok: ${p.stock}'),
                                trailing: Text(
                                    CurrencyFormatter.format(
                                        p.sellingPrice)),
                                onTap: () => _handlePick(sheetCtx, p),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _handlePick(BuildContext sheetContext, Product p) {
    _ReturnLine? existing;
    for (final line in _lines) {
      if (line.productId == p.id) {
        existing = line;
        break;
      }
    }
    if (_returnType == 'purchase' && (existing?.qty ?? 0) >= p.stock) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stok ${p.name} tidak mencukupi')),
      );
      return;
    }
    setState(() {
      if (existing == null) {
        _lines.add(_ReturnLine(
          productId: p.id,
          name: p.name,
          sku: p.sku,
          price: p.sellingPrice,
          stock: p.stock,
          qty: 1,
        ));
      } else {
        existing.qty += 1;
      }
    });
    Navigator.pop(sheetContext);
  }

  Future<void> _editQty(_ReturnLine line) async {
    final controller = TextEditingController(text: '${line.qty}');
    final maxQty = _returnType == 'purchase' ? line.stock : null;
    final picked = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        String? error;
        return StatefulBuilder(
          builder: (setDialogContext, setDialogState) {
            return AlertDialog(
              title: Text(line.name),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText:
                          maxQty != null ? 'Jumlah (maks. $maxQty)' : 'Jumlah',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(setDialogContext).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(setDialogContext),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () {
                    final value = int.tryParse(controller.text.trim());
                    if (value == null || value < 1) {
                      setDialogState(() => error = 'Jumlah minimal 1');
                    } else if (maxQty != null && value > maxQty) {
                      setDialogState(
                          () => error = 'Stok tidak mencukupi (maks. $maxQty)');
                    } else {
                      Navigator.pop(setDialogContext, value);
                    }
                  },
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (picked == null || !mounted) return;
    setState(() => line.qty = picked);
  }

  Future<void> _save() async {
    final reason = _reasonController.text.trim();
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tambahkan minimal 1 item retur')),
      );
      return;
    }
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alasan retur wajib diisi')),
      );
      return;
    }
    final userId = ref.read(authStateProvider).maybeWhen(
          authenticated: (user) => user.id,
          orElse: () => '',
        );
    if (userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sesi pengguna tidak ditemukan')),
      );
      return;
    }

    setState(() => _saving = true);

    String? saleId;
    String? customerId;
    String? notes;
    final refText = _refController.text.trim();
    if (refText.isNotEmpty) {
      if (_returnType == 'sale') {
        final saleResult =
            await ref.read(saleRepositoryProvider).getSaleByInvoice(refText);
        saleResult.fold(
          (failure) {
            notes = 'Ref: $refText';
          },
          (sale) {
            saleId = sale.id;
            customerId = sale.customerId;
          },
        );
      } else {
        notes = 'Ref: $refText';
      }
    }
    if (!mounted) return;

    final now = DateTime.now();
    final entity = Return(
      id: '',
      returnNumber: 'RET-${now.millisecondsSinceEpoch}',
      saleId: saleId,
      customerId: customerId,
      type: _returnType,
      userId: userId,
      returnDate: now,
      reason: reason,
      status: 'completed',
      total: _total,
      notes: notes,
      createdAt: now,
      updatedAt: now,
      items: [
        for (final line in _lines)
          ReturnItem(
            id: '',
            returnId: '',
            productId: line.productId,
            quantity: line.qty.toDouble(),
            price: line.price,
            subtotal: line.price * line.qty,
            reason: reason,
          ),
      ],
    );

    final result = await ref.read(returnRepositoryProvider).createReturn(entity);
    if (!mounted) return;
    setState(() => _saving = false);

    result.fold(
      (failure) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      ),
      (saved) {
        ref.invalidate(returnListProvider);
        ref.invalidate(productListProvider);
        ref.invalidate(productSearchProvider);
        ref.invalidate(lowStockProductsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Retur berhasil disimpan')),
        );
        context.pop();
      },
    );
  }
}
