import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../core/providers/user_provider.dart';
import '../../events/domain/event_type.dart';
import '../../products/domain/product_entry.dart';
import '../data/admin_providers.dart';
import '../data/admin_repository.dart';
import '../domain/i_admin_repository.dart';

class ProductsAdminScreen extends ConsumerStatefulWidget {
  const ProductsAdminScreen({super.key});

  @override
  ConsumerState<ProductsAdminScreen> createState() =>
      _ProductsAdminScreenState();
}

class _ProductsAdminScreenState extends ConsumerState<ProductsAdminScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  // Zakładki: [leczenie+odrobaczanie, szczepienia]
  static const _tabTypes = [EventType.medication, EventType.vaccination];

  static const _tabLists = [
    [EventType.medication, EventType.deworming],
    [EventType.vaccination],
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _tabTypes.length, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    if (profile == null || !profile.isAdmin) {
      return Scaffold(
        appBar: GradientAppBar(),
        body: const Center(child: Icon(Icons.lock_outline, size: 48)),
      );
    }

    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: GradientAppBar(
        title: Text(l10n.adminProductsTitle),
        bottom: TabBar(
          controller: _tabs,
          tabs: _tabTypes.map((t) => Tab(text: t.label(l10n))).toList(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: TabBarView(
          controller: _tabs,
          children: _tabLists
              .map((types) => _ProductList(types: types))
              .toList(),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          // Dla wspólnej zakładki leki/odrobaczanie — zapisujemy jako medication
          final type = _tabTypes[_tabs.index];
          final repo = ref.read(adminRepositoryProvider);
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
  const _ProductList({required this.types});
  final List<EventType> types;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final all = ref.watch(allProductsProvider).valueOrNull ?? [];
    final items = all.where((p) => types.contains(p.type)).toList();
    final repo = ref.read(adminRepositoryProvider);

    if (items.isEmpty) {
      return Center(
        child: Text(
          l10n.adminProductsEmpty,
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
                    title: Text(l10n.adminProductDeleteTitle),
                    content: Text('„${product.name}"'),
                    actions: [
                      DialogActions(
                        cancelLabel: l10n.commonCancel,
                        actionLabel: l10n.commonDelete,
                        onCancel: () => Navigator.pop(ctx, false),
                        onAction: () => Navigator.pop(ctx, true),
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
  final IAdminRepository repo;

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
      title: Text(l10n.adminProductAddTitle(widget.type.label(l10n))),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.adminProductFieldName),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_hasDisease) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _diseaseCtrl,
                decoration: InputDecoration(labelText: l10n.eventFieldDisease),
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.commonSave,
          loading: _loading,
          onCancel: () => Navigator.pop(context),
          onAction: () async {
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
        ),
      ],
    );
  }
}

// ── Dialog edycji ─────────────────────────────────────────────────────────────

class _EditProductDialog extends StatefulWidget {
  const _EditProductDialog({required this.product, required this.repo});
  final ProductEntry product;
  final IAdminRepository repo;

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
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.adminProductEditTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.adminProductFieldName),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_hasDisease) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _diseaseCtrl,
                decoration: InputDecoration(labelText: l10n.eventFieldDisease),
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.commonSave,
          loading: _loading,
          onCancel: () => Navigator.pop(context),
          onAction: () async {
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
        ),
      ],
    );
  }
}
