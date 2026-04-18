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

  /// Klucz: nazwa preparatu, wartość: choroba (może być null).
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
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final option = options.elementAt(index);
                  return ListTile(
                    dense: true,
                    title: Text(option),
                    onTap: () => onSelected(option),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
