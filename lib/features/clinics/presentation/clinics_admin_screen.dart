import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/user_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/grouped_card.dart';
import '../../products/domain/product_entry.dart';
import '../data/clinic_repository.dart';
import '../domain/clinic_address.dart';
import '../domain/vet_clinic.dart';

/// Admin panel → vet clinics: name, address and phone. Vet visits suggest
/// the names; the visit screen shows the address (route) and phone (call).
class ClinicsAdminScreen extends ConsumerWidget {
  const ClinicsAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    if (profile == null || !profile.isAdmin) {
      return const Scaffold(
        appBar: GradientAppBar(),
        body: Center(child: Icon(Icons.lock_outline, size: 48)),
      );
    }
    final l10n = AppLocalizations.of(context);
    final clinicsAsync = ref.watch(vetClinicsProvider);
    final clinics = clinicsAsync.valueOrNull ?? const <VetClinic>[];
    final theme = Theme.of(context);

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.adminClinicsTitle)),
      body: SafeArea(
        top: false,
        // Loading and a failed read (e.g. rules not deployed yet) must not
        // look like an empty database.
        child: clinicsAsync.hasError && !clinicsAsync.hasValue
            ? ErrorView(error: clinicsAsync.error!)
            : !clinicsAsync.hasValue
                ? const Center(child: CircularProgressIndicator())
                : clinics.isEmpty
                    ? Center(
                        child: Text(
                          l10n.adminClinicsEmpty,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    // Bottom padding keeps the last row clear of the FAB.
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                            AppTheme.screenGutter,
                            16,
                            AppTheme.screenGutter,
                            96),
                        children: [
                          GroupCard(children: [
                            for (final clinic in clinics)
                              GroupRow(
                                title: clinic.name,
                                subtitle: [clinic.address, clinic.phone]
                                    .whereType<String>()
                                    .join('\n'),
                                subtitleMaxLines: 3,
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: l10n.commonEdit,
                                      icon: Icon(Icons.edit_outlined,
                                          size: 20,
                                          color: theme
                                              .colorScheme.onSurfaceVariant),
                                      onPressed: () => showDialog<void>(
                                        context: context,
                                        barrierDismissible: false,
                                        builder: (_) =>
                                            _ClinicDialog(clinic: clinic),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l10n.commonDelete,
                                      icon: Icon(Icons.delete_outline,
                                          size: 20,
                                          color: theme.colorScheme.error),
                                      onPressed: () => _confirmDelete(
                                          context, ref, l10n, clinic),
                                    ),
                                  ],
                                ),
                              ),
                          ]),
                        ],
                      ),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: l10n.adminClinicAddTitle,
        onPressed: () => showDialog<void>(
          context: context,
          // Five fields – a tap beside the dialog must not throw them away.
          barrierDismissible: false,
          builder: (_) => const _ClinicDialog(),
        ),
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref,
      AppLocalizations l10n, VetClinic clinic) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminClinicDeleteTitle),
        content: Text(l10n.adminClinicDeleteName(clinic.name)),
        actions: [
          DialogActions(
            cancelLabel: l10n.commonCancel,
            actionLabel: l10n.commonDelete,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      final synced = await saveWithTimeout(
          ref.read(clinicRepositoryProvider).deleteClinic(clinic.id));
      if (!synced && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l10n.commonSavedOffline),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (e, st) {
      reportError(e, st, 'clinic delete failed');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, e)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }
}

/// Add ([clinic] null) or edit a clinic. Almost as wide as the screen – the
/// default dialog width left too little room for the city. The street gets
/// "ul." when saving if it has no street type; saving is blocked while the
/// name is taken or the postal code or phone is malformed.
class _ClinicDialog extends ConsumerStatefulWidget {
  const _ClinicDialog({this.clinic});

  final VetClinic? clinic;

  @override
  ConsumerState<_ClinicDialog> createState() => _ClinicDialogState();
}

class _ClinicDialogState extends ConsumerState<_ClinicDialog> {
  late final _name = TextEditingController(text: widget.clinic?.name ?? '');
  late final _street = TextEditingController(text: widget.clinic?.street ?? '');
  late final _postalCode =
      TextEditingController(text: widget.clinic?.postalCode ?? '');
  late final _city = TextEditingController(text: widget.clinic?.city ?? '');
  late final _phone = TextEditingController(text: widget.clinic?.phone ?? '');
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _street, _postalCode, _city, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Another clinic with the same name (case and spacing ignored). Not while
  /// saving: Firestore adds the new clinic to the list at once, before the
  /// server confirms – it flashed "already exists" at its own name.
  bool get _duplicate {
    if (_saving) return false;
    final key = normalizeProductName(_name.text);
    if (key.isEmpty) return false;
    final clinics = ref.watch(vetClinicsProvider).valueOrNull ?? const [];
    return clinics.any((c) =>
        c.id != widget.clinic?.id && normalizeProductName(c.name) == key);
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final repo = ref.read(clinicRepositoryProvider);
    final clinic = VetClinic(
      id: widget.clinic?.id ?? '',
      name: _name.text,
      street: _street.text,
      postalCode: _postalCode.text,
      city: _city.text,
      phone: _phone.text,
    );
    try {
      final synced = await saveWithTimeout(widget.clinic == null
          ? repo.addClinic(clinic)
          : repo.updateClinic(clinic));
      if (!mounted) return;
      if (!synced) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l10n.commonSavedOffline),
          behavior: SnackBarBehavior.floating,
        ));
      }
      Navigator.pop(context);
    } catch (e, st) {
      reportError(e, st, 'clinic save failed');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(errorMessage(l10n, e)),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final duplicate = _duplicate;
    final postalOk = isValidPostalCode(_postalCode.text);
    final phoneOk = isValidPhone(_phone.text);
    void changed(String _) => setState(() {});

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(widget.clinic == null
          ? l10n.adminClinicAddTitle
          : l10n.adminClinicEditTitle),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          // Room above the first field: the scroll view clips its floating
          // label otherwise.
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                autofocus: widget.clinic == null,
                // The visit's clinic field keeps 100 characters – a longer
                // name would no longer match its clinic.
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: l10n.adminClinicFieldName,
                  errorText: duplicate ? l10n.adminClinicDuplicate : null,
                ),
                textCapitalization: TextCapitalization.words,
                onChanged: changed,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _street,
                decoration: InputDecoration(
                  labelText: l10n.adminClinicFieldStreet,
                  hintText: l10n.adminClinicFieldStreetHint,
                ),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Just wide enough for 00-000 – the city gets the rest. A short
                  // label ("Kod"), kept small above the border, so the hint shows
                  // the format.
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _postalCode,
                      // Digits only – the dash goes in by itself (many
                      // keyboards have none on the numeric layout).
                      keyboardType: TextInputType.number,
                      inputFormatters: const [PostalCodeInputFormatter()],
                      decoration: InputDecoration(
                        labelText: l10n.adminClinicFieldPostalCode,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        hintText: '00-000',
                        errorText:
                            postalOk ? null : l10n.adminClinicPostalCodeInvalid,
                        errorMaxLines: 2,
                      ),
                      onChanged: changed,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _city,
                      decoration:
                          InputDecoration(labelText: l10n.adminClinicFieldCity),
                      textCapitalization: TextCapitalization.words,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: l10n.adminClinicFieldPhone,
                  errorText: phoneOk ? null : l10n.adminClinicPhoneInvalid,
                ),
                onChanged: changed,
              ),
            ],
          ),
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.commonSave,
          loading: _saving,
          onCancel: () => Navigator.pop(context),
          onAction:
              duplicate || !postalOk || !phoneOk ? null : () => _save(l10n),
        ),
      ],
    );
  }
}

/// Polish postal code as it is typed: digits only, at most five, with the
/// dash after the second one inserted automatically ("441" → "44-1"). The
/// cursor stays after the same digit.
class PostalCodeInputFormatter extends TextInputFormatter {
  const PostalCodeInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final cursor = newValue.selection.isValid
        ? newValue.selection.extentOffset.clamp(0, text.length)
        : text.length;
    var digits = text.replaceAll(RegExp(r'\D'), '');
    var digitsBeforeCursor =
        text.substring(0, cursor).replaceAll(RegExp(r'\D'), '').length;
    if (digits.length > 5) digits = digits.substring(0, 5);
    if (digitsBeforeCursor > 5) digitsBeforeCursor = 5;
    final formatted = digits.length > 2
        ? '${digits.substring(0, 2)}-${digits.substring(2)}'
        : digits;
    final offset =
        digitsBeforeCursor > 2 ? digitsBeforeCursor + 1 : digitsBeforeCursor;
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
