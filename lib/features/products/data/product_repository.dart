import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../events/domain/event_type.dart';
import '../domain/i_product_repository.dart';
import '../domain/product_entry.dart';

part 'product_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
ProductRepository productRepository(ProductRepositoryRef ref) =>
    ProductRepository();

/// Produkty dla danego typu zdarzenia — stream dla autocomplete.
final productsByTypeProvider =
    StreamProvider.autoDispose.family<List<ProductEntry>, EventType>(
  (ref, type) => ref.watch(productRepositoryProvider).watchByType(type),
);

/// Wspólna baza preparatów dla leczenia i odrobaczania.
final sharedMedicationProductsProvider =
    StreamProvider.autoDispose<List<ProductEntry>>(
  (ref) => ref.watch(productRepositoryProvider).watchShared(),
);

class ProductRepository implements IProductRepository {
  final _firestore = FirebaseFirestore.instance;
  final _uuid = const Uuid();

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection(AppConstants.productsCollection);

  Stream<List<ProductEntry>> watchByType(EventType type) => _col
      .where('type', isEqualTo: type.name)
      .orderBy('name')
      .snapshots()
      .map((s) => s.docs.map(ProductEntry.fromFirestore).toList());

  /// Preparaty leczenia i odrobaczania — wspólna pula, sortowana po stronie klienta.
  Stream<List<ProductEntry>> watchShared() => _col
      .where('type', whereIn: [
        EventType.medication.name,
        EventType.deworming.name,
      ])
      .snapshots()
      .map((s) {
        final list = s.docs.map(ProductEntry.fromFirestore).toList();
        list.sort((a, b) => a.name.compareTo(b.name));
        return list;
      });

  Stream<List<ProductEntry>> watchAll() => _col
      .orderBy('type')
      .snapshots()
      .map((s) => s.docs.map(ProductEntry.fromFirestore).toList());

  Future<void> addProduct({
    required String name,
    required EventType type,
    String? disease,
  }) async {
    final id = _uuid.v4();
    await _col.doc(id).set(ProductEntry(
          id: id,
          name: name.trim(),
          type: type,
          disease: disease?.trim().isEmpty == true ? null : disease?.trim(),
          createdAt: DateTime.now(),
        ).toFirestore());
  }

  Future<void> deleteProduct(String id) => _col.doc(id).delete();

  Future<void> updateProduct(ProductEntry product) =>
      _col.doc(product.id).update({
        'name': product.name.trim(),
        'disease': (product.disease?.trim().isEmpty == true)
            ? null
            : product.disease?.trim(),
      });
}
