import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/products/presentation/product_autocomplete_field.dart';

// "Medications given" holds several products; a suggestion replaces only the
// one being typed.
void main() {
  group('currentProductStart', () {
    test('the whole text when there is one product', () {
      expect(currentProductStart('Meta', 4), 0);
    });

    test('after a comma and space, a semicolon or a new line', () {
      expect(currentProductStart('Metacam, Bra', 12), 9);
      expect(currentProductStart('Metacam;Bra', 11), 8);
      expect(currentProductStart('Metacam; Bra', 12), 9);
      expect(currentProductStart('Metacam\nBra', 11), 8);
    });

    test('a decimal comma in a dose does not split', () {
      expect(currentProductStart('Metacam 0,5', 11), 0);
    });

    test('only the text before the cursor counts', () {
      // Cursor inside the first product.
      expect(currentProductStart('Meta, Bravecto', 4), 0);
    });
  });

  group('insertProduct', () {
    test('replaces the fragment and keeps the rest', () {
      final v = insertProduct('Metacam, bra', 12, 'Bravecto');
      expect(v.text, 'Metacam, Bravecto');
      expect(v.selection.extentOffset, 17);
    });

    test('text after the cursor stays', () {
      final v = insertProduct('meta\nBravecto', 4, 'Metacam');
      expect(v.text, 'Metacam\nBravecto');
      expect(v.selection.extentOffset, 7);
    });
  });
}
