import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'gradient_button.dart';

/// Standard dialog button pair: a flat soft pill (cancel) and a gradient
/// pill (action) of the same size and shape.
class DialogActions extends StatelessWidget {
  const DialogActions({
    super.key,
    required this.cancelLabel,
    required this.actionLabel,
    required this.onCancel,
    required this.onAction,
    this.loading = false,
  });

  final String cancelLabel;
  final String actionLabel;
  final VoidCallback onCancel;
  final VoidCallback? onAction;
  final bool loading;

  static const _height = 50.0;
  static const _radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: AppColors.of(context).track,
              foregroundColor: theme.colorScheme.onSurface,
              minimumSize: const Size(double.infinity, _height),
              textStyle: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(_radius),
              ),
            ),
            onPressed: loading ? null : onCancel,
            child: Text(cancelLabel),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GradientButton(
            height: _height,
            radius: _radius,
            shadow: false,
            onPressed: loading ? null : onAction,
            child: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : Text(actionLabel),
          ),
        ),
      ],
    );
  }
}

/// Look of a [DialogChoiceButton].
enum DialogChoiceStyle { soft, danger }

/// Full-width pill for dialogs that offer more than two choices, stacked
/// vertically; same size and shape as the [DialogActions] buttons.
class DialogChoiceButton extends StatelessWidget {
  const DialogChoiceButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.style = DialogChoiceStyle.soft,
  });

  final String label;
  final VoidCallback onPressed;
  final DialogChoiceStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final danger = style == DialogChoiceStyle.danger;
    return TextButton(
      style: TextButton.styleFrom(
        backgroundColor: danger ? colors.dangerBg : colors.track,
        foregroundColor: danger ? colors.dangerFg : theme.colorScheme.onSurface,
        minimumSize: const Size(double.infinity, DialogActions._height),
        textStyle:
            theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DialogActions._radius),
        ),
      ),
      onPressed: onPressed,
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}
