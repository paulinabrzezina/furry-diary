import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

class WeightEntry extends Equatable {
  const WeightEntry({
    required this.id,
    required this.petId,
    required this.weight,
    required this.date,
    this.note,
    this.userId,
  });

  final String id;
  final String petId;
  final double weight; // kg
  final DateTime date;
  final String? note;

  /// UID of the user who added the measurement (creator). Null for older entries.
  final String? userId;

  factory WeightEntry.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return WeightEntry(
      id: doc.id,
      petId: data['petId'] as String,
      weight: (data['weight'] as num).toDouble(),
      date: (data['date'] as Timestamp).toDate(),
      note: data['note'] as String?,
      userId: data['userId'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'petId': petId,
        'weight': weight,
        'date': Timestamp.fromDate(date),
        'note': note,
        'userId': userId,
      };

  WeightEntry copyWith({
    String? petId,
    double? weight,
    DateTime? date,
    Object? note = _sentinel,
    Object? userId = _sentinel,
  }) =>
      WeightEntry(
        id: id,
        petId: petId ?? this.petId,
        weight: weight ?? this.weight,
        date: date ?? this.date,
        note: note == _sentinel ? this.note : note as String?,
        userId: userId == _sentinel ? this.userId : userId as String?,
      );

  @override
  List<Object?> get props => [id, petId, weight, date, note, userId];
}

// Sentinel to distinguish null from "don't change" in copyWith
const _sentinel = Object();
