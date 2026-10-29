import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../data/calendar_gateway.dart';
import '../data/calendar_sync.dart';

/// Asks for calendar access, lets the user pick a calendar and starts
/// syncing into it. Does nothing when cancelled. Used by the settings row and
/// by the one-time offer after sign-in (MainShell).
Future<void> enableCalendarSync(BuildContext context, WidgetRef ref) async {
  final uid = ref.read(authUserProvider).valueOrNull?.uid;
  if (uid == null) return;
  final calendar = await _pickCalendar(context, ref);
  if (calendar == null) return;
  await ref.read(calendarSyncSettingsProvider.notifier).enable(calendar, uid);
}

/// Asks for access and lets the user pick a calendar; null = cancelled.
Future<DeviceCalendar?> _pickCalendar(
    BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final gateway = ref.read(calendarGatewayProvider);
  if (!await gateway.hasPermission() && !await gateway.requestPermission()) {
    if (!context.mounted) return null;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(
      content: Text(l10n.calendarSyncPermissionDenied),
      behavior: SnackBarBehavior.floating,
      action: SnackBarAction(
        label: l10n.notificationsOpenSettings,
        onPressed: openAppSettings,
      ),
    ));
    return null;
  }
  final calendars = await gateway.writableCalendars();
  if (!context.mounted) return null;
  if (calendars.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(l10n.calendarSyncNoCalendars),
      behavior: SnackBarBehavior.floating,
    ));
    return null;
  }
  final current =
      ref.read(calendarSyncSettingsProvider).valueOrNull?.calendarId;
  return showModalBottomSheet<DeviceCalendar>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(l10n.calendarSyncPickTitle,
                  style: Theme.of(ctx).textTheme.titleMedium),
              subtitle: Text(l10n.calendarSyncPickHint),
            ),
            for (final c in calendars)
              ListTile(
                leading: Icon(c.id == current
                    ? Icons.check_circle
                    : Icons.calendar_month_outlined),
                title: Text(c.name),
                subtitle: c.accountName != null && c.accountName != c.name
                    ? Text(c.accountName!)
                    : null,
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Settings row: Google Calendar sync on/off and the chosen calendar.
class CalendarSyncRow extends ConsumerStatefulWidget {
  const CalendarSyncRow({super.key});

  @override
  ConsumerState<CalendarSyncRow> createState() => _CalendarSyncRowState();
}

class _CalendarSyncRowState extends ConsumerState<CalendarSyncRow> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e, st) {
      reportError(e, st, 'calendar sync settings failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context).commonError),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enable() => _run(() => enableCalendarSync(context, ref));

  Future<void> _showOptions() async {
    final l10n = AppLocalizations.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.swap_horiz_rounded),
              title: Text(l10n.calendarSyncChange),
              onTap: () => Navigator.pop(ctx, 'change'),
            ),
            ListTile(
              leading: const Icon(Icons.event_busy_outlined),
              title: Text(l10n.calendarSyncDisable),
              onTap: () => Navigator.pop(ctx, 'disable'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'change') await _enable();
    if (choice == 'disable' && await _confirmDisable()) {
      await _run(
          () => ref.read(calendarSyncSettingsProvider.notifier).disable());
    }
  }

  Future<bool> _confirmDisable() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.calendarSyncDisable),
        content: Text(l10n.calendarSyncDisableBody),
        actions: [
          DialogActions(
            cancelLabel: l10n.commonCancel,
            actionLabel: l10n.calendarSyncDisableAction,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(calendarSyncSettingsProvider).valueOrNull;
    final enabled = settings != null;
    return InkWell(
      onTap: enabled ? _showOptions : _enable,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.settingsCalendarSync,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    enabled
                        ? l10n.settingsCalendarSyncOn(settings.calendarName)
                        : l10n.settingsCalendarSyncOff,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              Switch(
                value: enabled,
                onChanged: (on) => on
                    ? _enable()
                    : _confirmDisable().then((ok) {
                        if (ok) {
                          _run(() => ref
                              .read(calendarSyncSettingsProvider.notifier)
                              .disable());
                        }
                      }),
              ),
          ],
        ),
      ),
    );
  }
}
