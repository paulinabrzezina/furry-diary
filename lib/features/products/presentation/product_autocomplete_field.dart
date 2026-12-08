import 'package:flutter/material.dart';

class ProductAutocompleteField extends StatelessWidget {
  const ProductAutocompleteField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.productMap,
    required this.onSelected,
    this.showAllWhenEmpty = false,
    this.textCapitalization = TextCapitalization.none,
  });

  /// List every option as soon as the field is focused (e.g. the user's few
  /// vet clinics), not only once something is typed.
  final bool showAllWhenEmpty;
  final TextCapitalization textCapitalization;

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
        if (textEditingValue.text.isEmpty) {
          return showAllWhenEmpty ? options : const [];
        }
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
          textCapitalization: textCapitalization,
          // Scroll the form so the suggestions (up to 220 px below the
          // field) stay above the keyboard – they were hidden behind it.
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 260),
          decoration: InputDecoration(labelText: label, counterText: ''),
          onFieldSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: _optionsView,
    );
  }
}

/// A free-text field for several products ("Metacam, Bravecto" or one per
/// line) that suggests [products] for the one being typed: the text from the
/// last separator – a new line, ";" or a comma followed by a space – to the
/// cursor. A comma inside a dose ("0,5 ml") doesn't split. Picking a
/// suggestion replaces just that fragment.
class MultiProductAutocompleteField extends StatefulWidget {
  const MultiProductAutocompleteField({
    super.key,
    required this.controller,
    required this.label,
    required this.products,
  });

  final TextEditingController controller;
  final String label;
  final List<String> products;

  @override
  State<MultiProductAutocompleteField> createState() =>
      _MultiProductAutocompleteFieldState();
}

/// Where the product being typed at [cursor] starts in [text].
int currentProductStart(String text, int cursor) {
  final before = text.substring(0, cursor);
  var start = 0;
  for (final m in RegExp(r'\n|;|,\s').allMatches(before)) {
    start = m.end;
  }
  // Skip the spaces after the separator.
  while (start < cursor && before[start] == ' ') {
    start++;
  }
  return start;
}

/// [text] with the product being typed at [cursor] replaced by [product];
/// the cursor goes right after it.
TextEditingValue insertProduct(String text, int cursor, String product) {
  final start = currentProductStart(text, cursor);
  final result = text.substring(0, start) + product + text.substring(cursor);
  return TextEditingValue(
    text: result,
    selection: TextSelection.collapsed(offset: start + product.length),
  );
}

class _MultiProductAutocompleteFieldState
    extends State<MultiProductAutocompleteField> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  int _cursorOf(TextEditingValue v) => v.selection.isValid
      ? v.selection.extentOffset.clamp(0, v.text.length)
      : v.text.length;

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focusNode,
      optionsBuilder: (value) {
        final cursor = _cursorOf(value);
        final query = value.text
            .substring(currentProductStart(value.text, cursor), cursor)
            .trim()
            .toLowerCase();
        if (query.isEmpty) return const [];
        return widget.products.where((p) {
          final name = p.toLowerCase();
          return name.contains(query) && name != query;
        }).toList();
      },
      fieldViewBuilder: (context, ctrl, fn, onFieldSubmitted) {
        return TextFormField(
          controller: ctrl,
          focusNode: fn,
          minLines: 1,
          maxLines: 4,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 260),
          decoration: InputDecoration(labelText: widget.label),
        );
      },
      // Picking is handled here, not by RawAutocomplete's onSelected: it
      // first overwrites the whole field with the option, losing the other
      // products. Once inserted, the fragment equals the product, so the
      // suggestions close by themselves.
      optionsViewBuilder: (context, _, options) =>
          _optionsView(context, (product) {
        final v = widget.controller.value;
        widget.controller.value = insertProduct(v.text, _cursorOf(v), product);
      }, options),
    );
  }
}

/// Rounded white sheet just below the field, like the app's cards.
Widget _optionsView(BuildContext context,
    AutocompleteOnSelected<String> onSelected, Iterable<String> options) {
  final theme = Theme.of(context);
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
}
