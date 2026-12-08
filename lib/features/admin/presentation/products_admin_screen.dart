import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/grouped_card.dart';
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

  // Tabs: [medication+deworming, vaccinations]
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
      return const Scaffold(
        appBar: GradientAppBar(),
        body: Center(child: Icon(Icons.lock_outline, size: 48)),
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
          // For the shared medication/deworming tab – we save as medication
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

// ── Product list ──────────────────────────────────────────────────────────────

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
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }

    // Bottom padding keeps the last row clear of the FAB.
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppTheme.screenGutter, 16, AppTheme.screenGutter, 96),
      children: [
        GroupCard(children: [
          for (final product in items)
        GroupRow(
          title: product.name,
          subtitle: product.disease?.isNotEmpty == true ? product.disease : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(Icons.edit_outlined,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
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
        ),
        ]),
      ],
    );
  }
}

// ── Add dialog ────────────────────────────────────────────────────────────────

class _AddProductDialog extends ConsumerStatefulWidget {
  const _AddProductDialog({required this.type, required this.repo});
  final EventType type;
  final IAdminRepository repo;

  @override
  ConsumerState<_AddProductDialog> createState() => _AddProductDialogState();
}

class _AddProductDialogState extends ConsumerState<_AddProductDialog>
    with _ProductSaveMixin {
  @override
  final _nameCtrl = TextEditingController();
  final _diseaseCtrl = TextEditingController();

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
    final duplicate = _isDuplicate(widget.type);

    return AlertDialog(
      title: Text(l10n.adminProductAddTitle(widget.type.label(l10n))),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l10n.adminProductFieldName,
                errorText: duplicate ? l10n.adminProductDuplicate : null,
              ),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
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
          onAction: duplicate ? null : () async {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            setState(() => _loading = true);
            await _save(context, l10n, widget.repo.addProduct(
              name: name,
              type: widget.type,
              disease: _hasDisease ? _diseaseCtrl.text.trim() : null,
            ));
          },
        ),
      ],
    );
  }
}

// ── Edit dialog ───────────────────────────────────────────────────────────────

class _EditProductDialog extends ConsumerStatefulWidget {
  const _EditProductDialog({required this.product, required this.repo});
  final ProductEntry product;
  final IAdminRepository repo;

  @override
  ConsumerState<_EditProductDialog> createState() =>
      _EditProductDialogState();
}

class _EditProductDialogState extends ConsumerState<_EditProductDialog>
    with _ProductSaveMixin {
  @override
  late final TextEditingController _nameCtrl;
  late final TextEditingController _diseaseCtrl;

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
    final duplicate =
        _isDuplicate(widget.product.type, exceptId: widget.product.id);
    return AlertDialog(
      title: Text(l10n.adminProductEditTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l10n.adminProductFieldName,
                errorText: duplicate ? l10n.adminProductDuplicate : null,
              ),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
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
          onAction: duplicate ? null : () async {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            setState(() => _loading = true);
            await _save(context, l10n, widget.repo.updateProduct(ProductEntry(
              id: widget.product.id,
              name: name,
              type: widget.product.type,
              disease: _hasDisease ? _diseaseCtrl.text.trim() : null,
            )));
          },
        ),
      ],
    );
  }
}

/// Shared save flow of the product dialogs: closes on success, otherwise
/// shows an error and re-enables the button. The spinner used to stay on
/// forever when the write failed (no catch) or never got confirmed offline.
mixin _ProductSaveMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool _loading = false;

  TextEditingController get _nameCtrl;

  /// Whether the typed name already exists in [type]'s pool. The admin list
  /// is open behind the dialog, so the products are already loaded. Not
  /// while saving: Firestore adds the new product to the list at once, before
  /// the server confirms – it flashed "already exists" at its own name.
  bool _isDuplicate(EventType type, {String? exceptId}) {
    if (_loading) return false;
    final products = ref.watch(allProductsProvider).valueOrNull ?? const [];
    return findDuplicateProduct(products,
            name: _nameCtrl.text, type: type, exceptId: exceptId) !=
        null;
  }

  Future<void> _save(
      BuildContext context, AppLocalizations l10n, Future<void> write) async {
    try {
      await saveWithTimeout(write);
      if (context.mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('product save failed: $e');
      if (!context.mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l10n.commonError),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }
}
