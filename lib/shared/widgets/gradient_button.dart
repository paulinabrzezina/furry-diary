import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Primary action: a full-width pill with a light violet gradient.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.height = 54,
    this.radius = 18,
    this.shadow = true,
  });

  final VoidCallback? onPressed;
  final Widget child;

  /// Optional leading icon (e.g. "+" on "Add event").
  final IconData? icon;

  final double height;
  final double radius;

  /// Soft violet glow under the button; off inside dialogs, where it sits
  /// next to a flat cancel button.
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: AppTheme.gradientAccent.scale(enabled ? 1.0 : 0.5),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: enabled && shadow
            ? [
                BoxShadow(
                  color: AppTheme.accent.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: Colors.white70,
          minimumSize: Size(double.infinity, height),
          textStyle: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
        child: icon == null
            ? child
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22),
                  const SizedBox(width: 8),
                  Flexible(child: child),
                ],
              ),
      ),
    );
  }
}
