import 'package:flutter/material.dart';

/// Localized sentence with one inserted value (e.g. a pet name) in bold.
///
/// [text] is the l10n function that takes the value, e.g.
/// `(name) => l10n.petInviteBody(name)`; it is called with a marker so the
/// value can be found in the translated text whatever the word order.
class EmphasizedText extends StatelessWidget {
  const EmphasizedText({
    super.key,
    required this.text,
    required this.value,
    this.style,
  });

  final String Function(String value) text;
  final String value;
  final TextStyle? style;

  static const _marker = '\u0000';

  @override
  Widget build(BuildContext context) {
    final parts = text(_marker).split(_marker);
    final bold = (style ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w800,
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) TextSpan(text: value, style: bold),
            TextSpan(text: parts[i]),
          ],
        ],
      ),
    );
  }
}
