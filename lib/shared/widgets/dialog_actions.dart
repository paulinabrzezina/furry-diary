import 'package:flutter/material.dart';

import 'gradient_button.dart';

/// Standardowy zestaw przycisków dialogu: OutlinedButton (anuluj) + GradientButton (akcja).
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

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: loading ? null : onCancel,
            child: Text(cancelLabel),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GradientButton(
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
