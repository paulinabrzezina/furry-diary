import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/products/domain/product_entry.dart';

void main() {
  const products = [
    ProductEntry(id: 'a', name: 'Bravecto', type: EventType.medication),
    ProductEntry(id: 'b', name: 'Milbemax', type: EventType.deworming),
    ProductEntry(
        id: 'c', name: 'Nobivac DHPPi', type: EventType.vaccination),
  ];

  ProductEntry? find(String name, EventType type, {String? exceptId}) =>
      findDuplicateProduct(products,
          name: name, type: type, exceptId: exceptId);

  test('matches ignoring case and extra whitespace', () {
    expect(find('  bravecto ', EventType.medication)?.id, 'a');
    expect(find('nobivac   dhppi', EventType.vaccination)?.id, 'c');
  });

  test('medication and deworming share one pool', () {
    expect(find('Milbemax', EventType.medication)?.id, 'b');
    expect(find('Bravecto', EventType.deworming)?.id, 'a');
  });

  test('vaccinations are a separate pool', () {
    expect(find('Bravecto', EventType.vaccination), isNull);
    expect(find('Nobivac DHPPi', EventType.medication), isNull);
  });

  test('editing a product does not collide with itself', () {
    expect(find('BRAVECTO', EventType.medication, exceptId: 'a'), isNull);
    expect(find('Milbemax', EventType.medication, exceptId: 'a')?.id, 'b');
  });

  test('empty name is never a duplicate', () {
    expect(find('   ', EventType.medication), isNull);
  });
}
