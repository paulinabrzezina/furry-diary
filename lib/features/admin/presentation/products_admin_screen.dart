import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../events/domain/event_type.dart';
import '../../products/data/product_repository.dart';
import '../../products/domain/product_entry.dart';

final _allProductsProvider = StreamProvider<List<ProductEntry>>(
  (ref) => ref.watch(productRepositoryProvider).watchAll(),
);

class ProductsAdminScreen extends ConsumerStatefulWidget {
  const ProductsAdminScreen({super.key});

  @override
  ConsumerState<ProductsAdminScreen> createState() =>
      _ProductsAdminScreenState();
}

class _ProductsAdminScreenState extends ConsumerState<ProductsAdminScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  static const _types = [
    EventType.medication,
    EventType.vaccination,
    EventType.deworming,
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _types.length, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: GradientAppBar(
        title: const Text('Baza preparatów'),
        bottom: TabBar(
          controller: _tabs,
          tabs: _types.map((t) => Tab(text: t.label(l10n))).toList(),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: _types.map((t) => _ProductList(type: t)).toList(),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final type = _types[_tabs.index];
          final repo = ref.read(productRepositoryProvider);
          showDialog<void>(
            context: context,
            builder: (_) => _AddProductDialog(type: type, repo: repo),
          );
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

// ── Lista preparatów ──────────────────────────────────────────────────────────

class _ProductList extends ConsumerWidget {
  const _ProductList({required this.type});
  final EventType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(_allProductsProvider).valueOrNull ?? [];
    final items = all.where((p) => p.type == type).toList();
    final repo = ref.read(productRepositoryProvider);

    if (items.isEmpty) {
      return Center(
        child: Text(
          'Brak preparatów',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.outline,
              ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final product = items[i];
        return ListTile(
          title: Text(product.name),
          subtitle: product.disease?.isNotEmpty == true
              ? Text(
                  product.disease!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                )
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      _EditProductDialog(product: product, repo: repo),
                ),
              ),
              IconButton(
                icon: Icon(Icons.delete_outline,
                    size: 20, color: Theme.of(context).colorScheme.error),
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Usuń preparat?'),
                    content: Text('„${product.name}"'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Anuluj'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Usuń'),
                      ),
                    ],
                  ),
                ).then((confirm) {
                  if (confirm == true) repo.deleteProduct(product.id);
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Dialog dodawania ──────────────────────────────────────────────────────────

class _AddProductDialog extends StatefulWidget {
  const _AddProductDialog({required this.type, required this.repo});
  final EventType type;
  final ProductRepository repo;

  @override
  State<_AddProductDialog> createState() => _AddProductDialogState();
}

class _AddProductDialogState extends State<_AddProductDialog> {
  final _nameCtrl = TextEditingController();
  final _diseaseCtrl = TextEditingController();
  bool _loading = false;

  bool get _hasDisease => widget.type == EventType.vaccination;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _diseaseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return AlertDialog(
      title: Text('Dodaj preparat — ${widget.type.label(l10n)}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nazwa preparatu'),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_hasDisease) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _diseaseCtrl,
                decoration: const InputDecoration(labelText: 'Choroba'),
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _loading ? null : () async {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            setState(() => _loading = true);
            await widget.repo.addProduct(
              name: name,
              type: widget.type,
              disease: _hasDisease ? _diseaseCtrl.text.trim() : null,
            );
            if (mounted) Navigator.pop(context);
          },
          child: _loading
              ? const SizedBox(
                  width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.commonSave),
        ),
      ],
    );
  }
}

// ── Dialog edycji ─────────────────────────────────────────────────────────────

class _EditProductDialog extends StatefulWidget {
  const _EditProductDialog({required this.product, required this.repo});
  final ProductEntry product;
  final ProductRepository repo;

  @override
  State<_EditProductDialog> createState() => _EditProductDialogState();
}

class _EditProductDialogState extends State<_EditProductDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _diseaseCtrl;
  bool _loading = false;

  bool get _hasDisease => widget.product.type == EventType.vaccination;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.product.name);
    _diseaseCtrl = TextEditingController(text: widget.product.disease ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _diseaseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edytuj preparat'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nazwa preparatu'),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_hasDisease) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _diseaseCtrl,
                decoration: const InputDecoration(labelText: 'Choroba'),
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: _loading ? null : () async {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            setState(() => _loading = true);
            await widget.repo.updateProduct(ProductEntry(
              id: widget.product.id,
              name: name,
              type: widget.product.type,
              disease: _hasDisease ? _diseaseCtrl.text.trim() : null,
            ));
            if (mounted) Navigator.pop(context);
          },
          child: _loading
              ? const SizedBox(
                  width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Zapisz'),
        ),
      ],
    );
  }
}
