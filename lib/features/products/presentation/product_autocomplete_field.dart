import 'package:flutter/material.dart';

class ProductAutocompleteField extends StatelessWidget {
  const ProductAutocompleteField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.productMap,
    required this.onSelected,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;

  /// Key: product name, value: disease (may be null).
  final Map<String, String?> productMap;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final options = productMap.keys.toList();

    return RawAutocomplete<String>(
      textEditingController: controller,
      focusNode: focusNode,
      optionsBuilder: (textEditingValue) {
        if (textEditingValue.text.isEmpty) return const [];
        final query = textEditingValue.text.toLowerCase();
        return options.where((o) => o.toLowerCase().contains(query)).toList();
      },
      onSelected: (selection) {
        controller.text = selection;
        onSelected(selection);
      },
      fieldViewBuilder: (context, ctrl, fn, onFieldSubmitted) {
        return TextFormField(
          controller: ctrl,
          focusNode: fn,
          maxLength: 100,
          decoration: InputDecoration(labelText: label, counterText: ''),
          onFieldSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        final theme = Theme.of(context);
        // Rounded white sheet just below the field, like the app's cards.
        return Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Material(
              color: theme.colorScheme.surface,
              elevation: 6,
              shadowColor: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    final option = options.elementAt(index);
                    return InkWell(
                      onTap: () => onSelected(option),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        child: Text(
                          option,
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
