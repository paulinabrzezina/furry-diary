import 'package:flutter/material.dart';

import '../../features/events/domain/event_type.dart';
import '../../l10n/app_localizations.dart';

class EventBadge extends StatelessWidget {
  const EventBadge({super.key, required this.type});

  final EventType type;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: _color(context).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        type.label(l10n),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: _color(context),
        ),
      ),
    );
  }

  Color _color(BuildContext context) => switch (type) {
        EventType.vet => Colors.red,
        EventType.medication => Colors.orange,
        EventType.vaccination => Colors.blue,
        EventType.procedure => Colors.purple,
        EventType.deworming => Colors.teal,
        EventType.grooming => Colors.pink,
        EventType.other => Theme.of(context).colorScheme.outline,
      };
}
