import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../data/repositories/supplier_repository_impl.dart';
import '../../../domain/entities/supplier.dart';
import '../../providers/supplier/supplier_provider.dart';

class SupplierFormScreen extends ConsumerStatefulWidget {
  final String? supplierId;

  const SupplierFormScreen({super.key, this.supplierId});

  @override
  ConsumerState<SupplierFormScreen> createState() =>
      _SupplierFormScreenState();
}

class _SupplierFormScreenState extends ConsumerState<SupplierFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _cityController = TextEditingController();
  final _contactController = TextEditingController();
  Supplier? _existing;
  bool _loading = true;
  String? _loadError;
  bool _saving = false;

  bool get _isEdit => widget.supplierId != null;

  @override
  void initState() {
    super.initState();
    if (widget.supplierId == null) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  String? _opt(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _load() async {
    final id = widget.supplierId;
    if (id == null) return;
    final result = await ref.read(supplierRepositoryProvider).getSupplier(id);
    if (!mounted) return;
    result.fold(
      (failure) {
        setState(() {
          _loading = false;
          _loadError = failure.message;
        });
      },
      (supplier) {
        setState(() {
          _existing = supplier;
          _nameController.text = supplier.name;
          _phoneController.text = supplier.phone ?? '';
          _emailController.text = supplier.email ?? '';
          _addressController.text = supplier.address ?? '';
          _cityController.text = supplier.city ?? '';
          _contactController.text = supplier.contactPerson ?? '';
          _loading = false;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Supplier' : 'Tambah Supplier'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_loadError != null) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            _loadError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Nama Supplier',
                        prefixIcon: Icon(Icons.business),
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Nama wajib diisi' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _phoneController,
                      decoration: const InputDecoration(
                        labelText: 'No. Telepon',
                        prefixIcon: Icon(Icons.phone),
                      ),
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _emailController,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email),
                      ),
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _addressController,
                      decoration: const InputDecoration(
                        labelText: 'Alamat',
                        prefixIcon: Icon(Icons.location_on),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _cityController,
                      decoration: const InputDecoration(
                        labelText: 'Kota',
                        prefixIcon: Icon(Icons.location_city),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _contactController,
                      decoration: const InputDecoration(
                        labelText: 'Kontak Person',
                        prefixIcon: Icon(Icons.person),
                      ),
                    ),
                    const SizedBox(height: 32),
                    FilledButton(
                      onPressed:
                          (_saving || _loadError != null) ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Simpan'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);

    final name = _nameController.text.trim();
    final now = DateTime.now();
    final repository = ref.read(supplierRepositoryProvider);

    final existing = _existing;
    final result = existing != null
        ? await repository.updateSupplier(Supplier(
            id: existing.id,
            name: name,
            phone: _opt(_phoneController),
            email: _opt(_emailController),
            address: _opt(_addressController),
            city: _opt(_cityController),
            contactPerson: _opt(_contactController),
            npwp: existing.npwp,
            isActive: existing.isActive,
            createdAt: existing.createdAt,
            updatedAt: now,
          ))
        : await repository.createSupplier(Supplier(
            id: const Uuid().v4(),
            name: name,
            phone: _opt(_phoneController),
            email: _opt(_emailController),
            address: _opt(_addressController),
            city: _opt(_cityController),
            contactPerson: _opt(_contactController),
            createdAt: now,
            updatedAt: now,
          ));

    if (!mounted) return;
    setState(() => _saving = false);

    result.fold(
      (failure) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      ),
      (saved) {
        ref.invalidate(supplierListProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isEdit
                ? 'Supplier berhasil diperbarui'
                : 'Supplier berhasil ditambahkan'),
          ),
        );
        context.pop();
      },
    );
  }
}
