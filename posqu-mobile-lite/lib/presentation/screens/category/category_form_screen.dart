import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../data/repositories/category_repository_impl.dart';
import '../../../domain/entities/category.dart';
import '../../providers/category/category_provider.dart';
import '../../providers/product/product_provider.dart';

class CategoryFormScreen extends ConsumerStatefulWidget {
  final String? categoryId;

  const CategoryFormScreen({super.key, this.categoryId});

  @override
  ConsumerState<CategoryFormScreen> createState() =>
      _CategoryFormScreenState();
}

class _CategoryFormScreenState extends ConsumerState<CategoryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  Category? _existing;
  bool _loading = true;
  String? _loadError;
  bool _saving = false;

  bool get _isEdit => widget.categoryId != null;

  @override
  void initState() {
    super.initState();
    if (widget.categoryId == null) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.categoryId;
    if (id == null) return;
    final result = await ref.read(categoryRepositoryProvider).getCategory(id);
    if (!mounted) return;
    result.fold(
      (failure) {
        setState(() {
          _loading = false;
          _loadError = failure.message;
        });
      },
      (category) {
        setState(() {
          _existing = category;
          _nameController.text = category.name;
          _descController.text = category.description ?? '';
          _loading = false;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Kategori' : 'Tambah Kategori'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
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
                        labelText: 'Nama Kategori',
                        prefixIcon: Icon(Icons.category),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Nama kategori wajib diisi'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _descController,
                      decoration: const InputDecoration(
                        labelText: 'Deskripsi (opsional)',
                        prefixIcon: Icon(Icons.description),
                      ),
                      maxLines: 3,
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
    final desc = _descController.text.trim();
    final now = DateTime.now();
    final repository = ref.read(categoryRepositoryProvider);

    final existing = _existing;
    final result = existing != null
        ? await repository.updateCategory(Category(
            id: existing.id,
            name: name,
            description: desc.isEmpty ? null : desc,
            icon: existing.icon,
            color: existing.color,
            isActive: existing.isActive,
            productCount: existing.productCount,
            createdAt: existing.createdAt,
            updatedAt: now,
          ))
        : await repository.createCategory(Category(
            id: const Uuid().v4(),
            name: name,
            description: desc.isEmpty ? null : desc,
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
        ref.invalidate(categoryListProvider);
        ref.invalidate(productListProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isEdit
                ? 'Kategori berhasil diperbarui'
                : 'Kategori berhasil ditambahkan'),
          ),
        );
        context.pop();
      },
    );
  }
}
