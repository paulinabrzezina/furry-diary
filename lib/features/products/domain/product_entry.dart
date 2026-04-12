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

  /// Typ zdarzenia, do którego należy preparat (medication / vaccination / deworming).
  final EventType type;

  /// Choroba powiązana z preparatem — głównie dla szczepionek.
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
