import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

class WeightEntry extends Equatable {
  const WeightEntry({
    required this.id,
    required this.petId,
    required this.weight,
    required this.date,
    this.note,
  });

  final String id;
  final String petId;
  final double weight; // kg
  final DateTime date;
  final String? note;

  factory WeightEntry.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return WeightEntry(
      id: doc.id,
      petId: data['petId'] as String,
      weight: (data['weight'] as num).toDouble(),
      date: (data['date'] as Timestamp).toDate(),
      note: data['note'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'petId': petId,
        'weight': weight,
        'date': Timestamp.fromDate(date),
        'note': note,
      };

  @override
  List<Object?> get props => [id, petId, weight, date, note];
}
