import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../l10n/app_localizations.dart';
import 'gradient_button.dart';
import 'paw_svg_icon.dart';

/// "No pets yet" state with the primary add button (home and pets tabs).
class EmptyPets extends StatelessWidget {
  const EmptyPets({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: PawSvgIcon(size: 56, color: scheme.primary),
            ),
            const SizedBox(height: 20),
            Text(
              l10n.petsListEmpty,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: GradientButton(
                icon: Icons.add_rounded,
                onPressed: () => context.push(AppRoutes.petAdd),
                child: Text(l10n.petAddButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
