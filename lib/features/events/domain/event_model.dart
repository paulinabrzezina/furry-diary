import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'event_type.dart';
import 'recurrence_config.dart';

typedef ReminderMinutes = int?;

class PetEvent extends Equatable {
  const PetEvent({
    required this.id,
    required this.userId,
    this.petId,
    required this.title,
    required this.type,
    required this.dateTime,
    this.notes,
    this.reminderMinutes,
    this.isDone = false,
    this.doneAt,
    this.notificationId,
    this.recurrence,
    this.product,
    this.disease,
    this.isTemplate = false,
    this.recurrenceExceptions = const [],
    this.recurrenceCompletions = const [],
    this.templateId,
  });

  final String id;
  final String userId;
  final String? petId;
  final String title;
  final EventType type;
  final DateTime dateTime;
  final String? notes;
  final ReminderMinutes reminderMinutes;
  final bool isDone;
  /// Data wykonania (ustawiana przy markAsDone dla zwykłych wydarzeń).
  final DateTime? doneAt;
  final int? notificationId;
  final RecurrenceConfig? recurrence;

  /// Preparat (dla: leczenie, szczepienie, odrobaczanie).
  final String? product;

  /// Choroba (tylko dla: szczepienie).
  final String? disease;

  /// True jeśli to jest dokument szablonu serii powtarzalnej (fixed).
  /// Szablony nie są wyświetlane bezpośrednio — generują wirtualne wystąpienia.
  final bool isTemplate;

  /// Klucze dat (YYYY-MM-DD) usuniętych wystąpień (tylko na szablonie).
  final List<String> recurrenceExceptions;

  /// Klucze dat (YYYY-MM-DD) ukończonych wystąpień (tylko na szablonie).
  final List<String> recurrenceCompletions;

  /// ID szablonu — ustawione na wirtualnych wystąpieniach generowanych z szablonu.
  /// Null dla zwykłych wydarzeń i dla samych szablonów.
  final String? templateId;

  /// Wirtualne wystąpienie jest "done" jeśli jego data jest w recurrenceCompletions szablonu.
  bool get isVirtual => templateId != null;

  factory PetEvent.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final rec = data['recurrence'] as Map<String, dynamic>?;
    return PetEvent(
      id: doc.id,
      userId: data['userId'] as String,
      petId: data['petId'] as String?,
      title: data['title'] as String,
      type: EventType.fromString(data['type'] as String? ?? 'other'),
      dateTime: (data['dateTime'] as Timestamp).toDate(),
      notes: data['notes'] as String?,
      reminderMinutes: data['reminderMinutes'] as int?,
      isDone: data['isDone'] as bool? ?? false,
      doneAt: (data['doneAt'] as Timestamp?)?.toDate(),
      notificationId: data['notificationId'] as int?,
      recurrence: rec != null ? RecurrenceConfig.fromMap(rec) : null,
      product: data['product'] as String?,
      disease: data['disease'] as String?,
      isTemplate: data['isTemplate'] as bool? ?? false,
      recurrenceExceptions: (data['recurrenceExceptions'] as List<dynamic>?)
              ?.cast<String>() ??
          const [],
      recurrenceCompletions: (data['recurrenceCompletions'] as List<dynamic>?)
              ?.cast<String>() ??
          const [],
      templateId: data['templateId'] as String?,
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
        'doneAt': doneAt != null ? Timestamp.fromDate(doneAt!) : null,
        'notificationId': notificationId,
        'recurrence': recurrence?.toMap(),
        'product': product,
        'disease': disease,
        'isTemplate': isTemplate,
        'recurrenceExceptions': recurrenceExceptions,
        'recurrenceCompletions': recurrenceCompletions,
        'templateId': templateId,
      };

  PetEvent copyWith({
    Object? petId = _sentinel,
    String? title,
    EventType? type,
    DateTime? dateTime,
    Object? notes = _sentinel,
    ReminderMinutes? reminderMinutes,
    bool? isDone,
    Object? doneAt = _sentinel,
    int? notificationId,
    bool? isTemplate,
    List<String>? recurrenceExceptions,
    List<String>? recurrenceCompletions,
    Object? recurrence = _sentinel,
    Object? product = _sentinel,
    Object? disease = _sentinel,
    Object? templateId = _sentinel,
  }) =>
      PetEvent(
        id: id,
        userId: userId,
        petId: petId == _sentinel ? this.petId : petId as String?,
        title: title ?? this.title,
        type: type ?? this.type,
        dateTime: dateTime ?? this.dateTime,
        notes: notes == _sentinel ? this.notes : notes as String?,
        reminderMinutes: reminderMinutes ?? this.reminderMinutes,
        isDone: isDone ?? this.isDone,
        doneAt: doneAt == _sentinel ? this.doneAt : doneAt as DateTime?,
        notificationId: notificationId ?? this.notificationId,
        isTemplate: isTemplate ?? this.isTemplate,
        recurrenceExceptions: recurrenceExceptions ?? this.recurrenceExceptions,
        recurrenceCompletions:
            recurrenceCompletions ?? this.recurrenceCompletions,
        recurrence: recurrence == _sentinel
            ? this.recurrence
            : recurrence as RecurrenceConfig?,
        product: product == _sentinel ? this.product : product as String?,
        disease: disease == _sentinel ? this.disease : disease as String?,
        templateId:
            templateId == _sentinel ? this.templateId : templateId as String?,
      );

  @override
  List<Object?> get props => [
        id, userId, petId, title, type, dateTime,
        notes, reminderMinutes, isDone, doneAt, notificationId, recurrence,
        product, disease, isTemplate, recurrenceExceptions,
        recurrenceCompletions, templateId,
      ];
}

// Sentinel do rozróżnienia null od "nie zmieniaj" w copyWith
const _sentinel = Object();
