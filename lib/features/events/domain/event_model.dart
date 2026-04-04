import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'event_type.dart';
import 'recurrence_config.dart';

typedef ReminderMinutes = int?;

class PetEvent extends Equatable {
  const PetEvent({
    required this.id,
    required this.userId,
    required this.petId,
    required this.title,
    required this.type,
    required this.dateTime,
    this.notes,
    this.reminderMinutes,
    this.isDone = false,
    this.notificationId,
    this.recurrence,
    this.product,
    this.disease,
    this.occurrenceNumber = 1,
  });

  final String id;
  final String userId;
  final String petId;
  final String title;
  final EventType type;
  final DateTime dateTime;
  final String? notes;
  final ReminderMinutes reminderMinutes;
  final bool isDone;
  final int? notificationId;
  final RecurrenceConfig? recurrence;

  /// Preparat (dla: leczenie, szczepienie, odrobaczanie).
  final String? product;

  /// Choroba (tylko dla: szczepienie).
  final String? disease;

  /// Numer tego wystąpienia w serii powtarzającej się (zaczyna od 1).
  final int occurrenceNumber;

  factory PetEvent.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final rec = data['recurrence'] as Map<String, dynamic>?;
    return PetEvent(
      id: doc.id,
      userId: data['userId'] as String,
      petId: data['petId'] as String,
      title: data['title'] as String,
      type: EventType.fromString(data['type'] as String? ?? 'other'),
      dateTime: (data['dateTime'] as Timestamp).toDate(),
      notes: data['notes'] as String?,
      reminderMinutes: data['reminderMinutes'] as int?,
      isDone: data['isDone'] as bool? ?? false,
      notificationId: data['notificationId'] as int?,
      recurrence:
          rec != null ? RecurrenceConfig.fromMap(rec) : null,
      product: data['product'] as String?,
      disease: data['disease'] as String?,
      occurrenceNumber: data['occurrenceNumber'] as int? ?? 1,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'userId': userId,
        'petId': petId,
        'title': title,
        'type': type.name,
        'dateTime': Timestamp.fromDate(dateTime),
        'notes': notes,
        'reminderMinutes': reminderMinutes,
        'isDone': isDone,
        'notificationId': notificationId,
        'recurrence': recurrence?.toMap(),
        'product': product,
        'disease': disease,
        'occurrenceNumber': occurrenceNumber,
      };

  PetEvent copyWith({
    String? title,
    EventType? type,
    DateTime? dateTime,
    String? notes,
    ReminderMinutes? reminderMinutes,
    bool? isDone,
    int? notificationId,
    int? occurrenceNumber,
    Object? recurrence = _sentinel,
    Object? product = _sentinel,
    Object? disease = _sentinel,
  }) =>
      PetEvent(
        id: id,
        userId: userId,
        petId: petId,
        title: title ?? this.title,
        type: type ?? this.type,
        dateTime: dateTime ?? this.dateTime,
        notes: notes ?? this.notes,
        reminderMinutes: reminderMinutes ?? this.reminderMinutes,
        isDone: isDone ?? this.isDone,
        notificationId: notificationId ?? this.notificationId,
        occurrenceNumber: occurrenceNumber ?? this.occurrenceNumber,
        recurrence: recurrence == _sentinel
            ? this.recurrence
            : recurrence as RecurrenceConfig?,
        product: product == _sentinel ? this.product : product as String?,
        disease: disease == _sentinel ? this.disease : disease as String?,
      );

  @override
  List<Object?> get props => [
        id, userId, petId, title, type, dateTime,
        notes, reminderMinutes, isDone, notificationId, recurrence,
        product, disease, occurrenceNumber,
      ];
}

// Sentinel do rozróżnienia null od "nie zmieniaj" w copyWith
const _sentinel = Object();
