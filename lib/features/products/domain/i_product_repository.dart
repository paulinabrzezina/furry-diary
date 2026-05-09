import '../../events/domain/event_type.dart';
import 'product_entry.dart';

abstract class IProductRepository {
  Stream<List<ProductEntry>> watchByType(EventType type);
  Stream<List<ProductEntry>> watchShared();
  Stream<List<ProductEntry>> watchAll();

  Future<void> addProduct({
    required String name,
    required EventType type,
    String? disease,
  });

  Future<void> deleteProduct(String id);
  Future<void> updateProduct(ProductEntry product);
}
