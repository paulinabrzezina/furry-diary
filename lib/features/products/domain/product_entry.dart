import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../../events/domain/event_type.dart';

class ProductEntry extends Equatable {
  const ProductEntry({
    required this.id,
    required this.name,
    required this.type,
    this.disease,
    this.createdAt,
  });

  final String id;
  final String name;

  /// The event type the product belongs to (medication / vaccination / deworming).
  final EventType type;

  /// Disease associated with the product – mainly for vaccines.
  final String? disease;
  final DateTime? createdAt;

  factory ProductEntry.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return ProductEntry(
      id: doc.id,
      name: data['name'] as String,
      type: EventType.fromString(data['type'] as String? ?? 'medication'),
      disease: data['disease'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'type': type.name,
        if (disease != null && disease!.isNotEmpty) 'disease': disease,
        'createdAt': createdAt != null
            ? Timestamp.fromDate(createdAt!)
            : FieldValue.serverTimestamp(),
      };

  @override
  List<Object?> get props => [id, name, type, disease];
}

/// Medication and deworming share one pool (the event form suggests both for
/// either type, and the admin panel lists them in one tab); vaccinations have
/// their own.
bool sameProductPool(EventType a, EventType b) => _pool(a) == _pool(b);

EventType _pool(EventType t) =>
    t == EventType.deworming ? EventType.medication : t;

/// Name used for duplicate detection: case-insensitive, whitespace collapsed.
String normalizeProductName(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The product in [products] that [name] would duplicate within [type]'s
/// pool, or null. [exceptId] skips the product being edited.
ProductEntry? findDuplicateProduct(
  Iterable<ProductEntry> products, {
  required String name,
  required EventType type,
  String? exceptId,
}) {
  final key = normalizeProductName(name);
  if (key.isEmpty) return null;
  for (final p in products) {
    if (p.id != exceptId &&
        sameProductPool(p.type, type) &&
        normalizeProductName(p.name) == key) {
      return p;
    }
  }
  return null;
}
