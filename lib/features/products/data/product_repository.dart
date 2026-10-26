import 'package:cloud_firestore/cloud_firestore.dart';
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

/// Products for a given event type – stream for autocomplete.
final productsByTypeProvider =
    StreamProvider.autoDispose.family<List<ProductEntry>, EventType>(
  (ref, type) => ref.watch(productRepositoryProvider).watchByType(type),
);

/// Shared product database for medication and deworming.
final sharedMedicationProductsProvider =
    StreamProvider.autoDispose<List<ProductEntry>>(
  (ref) => ref.watch(productRepositoryProvider).watchShared(),
);

class ProductRepository implements IProductRepository {
  ProductRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final _uuid = const Uuid();

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection(AppConstants.productsCollection);

  @override
  Stream<List<ProductEntry>> watchByType(EventType type) => _col
      .where('type', isEqualTo: type.name)
      .orderBy('name')
      .snapshots()
      .map((s) => s.docs.map(ProductEntry.fromFirestore).toList());

  /// Medication and deworming products – shared pool, sorted client-side.
  @override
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

  @override
  Stream<List<ProductEntry>> watchAll() => _col
      .orderBy('type')
      .snapshots()
      .map((s) => s.docs.map(ProductEntry.fromFirestore).toList());

  @override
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

  @override
  Future<void> deleteProduct(String id) => _col.doc(id).delete();

  @override
  Future<void> updateProduct(ProductEntry product) =>
      _col.doc(product.id).update({
        'name': product.name.trim(),
        'disease': (product.disease?.trim().isEmpty == true)
            ? null
            : product.disease?.trim(),
      });
}
