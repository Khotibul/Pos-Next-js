import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/currency_formatter.dart';
import '../../../data/repositories/purchase_repository_impl.dart';
import '../../../domain/entities/product.dart';
import '../../../domain/entities/purchase.dart';
import '../../providers/product/product_provider.dart';
import '../../providers/purchase/purchase_provider.dart';
import '../../providers/supplier/supplier_provider.dart';

class PurchaseFormScreen extends ConsumerStatefulWidget {
  const PurchaseFormScreen({super.key});

  @override
  ConsumerState<PurchaseFormScreen> createState() =>
      _PurchaseFormScreenState();
}

/// Satu baris item pembelian (produk + harga beli + jumlah).
class _PurchaseLine {
  _PurchaseLine({
    required this.productId,
    required this.name,
    required this.sku,
    required this.costPrice,
    required this.qty,
  });

  final String productId;
  final String name;
  final String sku;
  double costPrice;
  int qty;
}

class _PurchaseFormScreenState extends ConsumerState<PurchaseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _invoiceController = TextEditingController();
  final _notesController = TextEditingController();
  DateTime _purchaseDate = DateTime.now();
  String? _supplierId;
  final List<_PurchaseLine> _lines = [];
  bool _saving = false;

  @override
  void dispose() {
    _invoiceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  double get _subtotal =>
      _lines.fold<double>(0, (sum, line) => sum + line.costPrice * line.qty);

  @override
  Widget build(BuildContext context) {
    final suppliers =
        ref.watch(supplierListProvider).valueOrNull ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('Pembelian Baru')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _invoiceController,
                decoration: const InputDecoration(
                  labelText: 'No. Invoice',
                  prefixIcon: Icon(Icons.receipt),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'No. invoice wajib diisi'
                    : null,
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.calendar_today),
                title: const Text('Tanggal Pembelian'),
                subtitle: Text(
                  '${_purchaseDate.day}/${_purchaseDate.month}/${_purchaseDate.year}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: _purchaseDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (date != null) setState(() => _purchaseDate = date);
                },
              ),
              const SizedBox(height: 16),
              _buildItemsCard(context),
              if (_lines.isNotEmpty) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Subtotal',
                        style: Theme.of(context).textTheme.titleSmall),
                    Text(
                      CurrencyFormatter.format(_subtotal),
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _supplierId,
                decoration: const InputDecoration(
                  labelText: 'Supplier (opsional)',
                  prefixIcon: Icon(Icons.business),
                ),
                hint: const Text('Tanpa supplier'),
                items: [
                  const DropdownMenuItem<String>(
                      value: null, child: Text('Tanpa supplier')),
                  for (final s in suppliers)
                    DropdownMenuItem<String>(
                      value: s.id,
                      child: Text(s.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _supplierId = v),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                decoration: const InputDecoration(
                  labelText: 'Catatan',
                  prefixIcon: Icon(Icons.notes),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 32),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Simpan Pembelian'),
              ),
            ],
          ),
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
                  label: const Text('Tambah'),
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

  Widget _buildLineTile(_PurchaseLine line) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title:
          Text(line.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          '${line.sku} • ${CurrencyFormatter.format(line.costPrice)} × ${line.qty}'),
      onTap: () => _editLine(line),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            CurrencyFormatter.format(line.costPrice * line.qty),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          IconButton(
            onPressed: () => _editLine(line),
            icon: const Icon(Icons.edit_outlined, size: 20),
            tooltip: 'Ubah harga/jumlah',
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
                                subtitle: Text(
                                    '${p.sku} • Harga beli: ${CurrencyFormatter.format(p.costPrice)}'),
                                trailing:
                                    Text(CurrencyFormatter.format(p.costPrice)),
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
    setState(() {
      _PurchaseLine? existing;
      for (final line in _lines) {
        if (line.productId == p.id) {
          existing = line;
          break;
        }
      }
      if (existing == null) {
        _lines.add(_PurchaseLine(
          productId: p.id,
          name: p.name,
          sku: p.sku,
          costPrice: p.costPrice,
          qty: 1,
        ));
      } else {
        existing.qty += 1;
      }
    });
    Navigator.pop(sheetContext);
  }

  Future<void> _editLine(_PurchaseLine line) async {
    final priceText = line.costPrice == line.costPrice.roundToDouble()
        ? '${line.costPrice.round()}'
        : '${line.costPrice}';
    final priceController = TextEditingController(text: priceText);
    final qtyController = TextEditingController(text: '${line.qty}');

    final picked = await showDialog<List<num>>(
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
                    controller: priceController,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Harga beli (Rp)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: qtyController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Jumlah',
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
                    final price =
                        double.tryParse(priceController.text.trim());
                    final qty = int.tryParse(qtyController.text.trim());
                    if (price == null || price < 0) {
                      setDialogState(() => error = 'Harga beli tidak valid');
                    } else if (qty == null || qty < 1) {
                      setDialogState(() => error = 'Jumlah minimal 1');
                    } else {
                      Navigator.pop(setDialogContext, <num>[price, qty]);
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

    priceController.dispose();
    qtyController.dispose();
    if (picked == null || !mounted) return;
    setState(() {
      line.costPrice = picked[0].toDouble();
      line.qty = picked[1].toInt();
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tambahkan minimal 1 item pembelian')),
      );
      return;
    }

    setState(() => _saving = true);

    final now = DateTime.now();
    final purchaseId = const Uuid().v4();
    final notes = _notesController.text.trim();
    final total = _subtotal;
    final purchase = Purchase(
      id: purchaseId,
      orderNo: _invoiceController.text.trim(),
      supplierId: _supplierId,
      status: 'RECEIVED',
      subtotal: total,
      tax: 0,
      total: total,
      notes: notes.isEmpty ? null : notes,
      createdAt: DateTime(_purchaseDate.year, _purchaseDate.month,
          _purchaseDate.day, now.hour, now.minute, now.second),
      updatedAt: now,
      items: [
        for (final line in _lines)
          PurchaseItem(
            id: const Uuid().v4(),
            purchaseOrderId: purchaseId,
            productId: line.productId,
            name: line.name,
            sku: line.sku,
            qty: line.qty.toDouble(),
            costPrice: line.costPrice,
            lineTotal: line.costPrice * line.qty,
          ),
      ],
    );

    final result =
        await ref.read(purchaseRepositoryProvider).createPurchase(purchase);
    if (!mounted) return;
    setState(() => _saving = false);

    result.fold(
      (failure) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      ),
      (saved) {
        ref.invalidate(purchaseListProvider);
        ref.invalidate(productListProvider);
        ref.invalidate(productSearchProvider);
        ref.invalidate(lowStockProductsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pembelian berhasil disimpan')),
        );
        context.pop();
      },
    );
  }
}
