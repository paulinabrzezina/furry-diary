import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    // Szczegóły błędu widoczne tylko w trybie debug — nigdy dla użytkownika.
    if (kDebugMode) debugPrint('[ErrorView] $error');

    final l10n = AppLocalizations.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline,
              size: 48, color: Theme.of(context).colorScheme.error),
          const SizedBox(height: 12),
          Text(l10n.commonError,
              style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }
}
