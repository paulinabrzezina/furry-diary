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
    this.clinic,
    this.visitReason,
    this.recommendations,
    this.medicationsGiven,
    this.proceduresPerformed,
    this.isTemplate = false,
    this.recurrenceExceptions = const [],
    this.recurrenceCompletions = const [],
    this.recurrenceDoneAt = const {},
    this.templateId,
    this.viewerIds = const [],
    this.assigneeId,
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
  /// When the event was actually done (markAsDone, editable afterwards).
  /// For a virtual occurrence it comes from the template's [recurrenceDoneAt].
  final DateTime? doneAt;
  final int? notificationId;
  final RecurrenceConfig? recurrence;

  /// Product (for: treatment, vaccination, deworming).
  final String? product;

  /// Disease (only for: vaccination).
  final String? disease;

  /// Vet clinic (only for: vet). Remembered on the user's profile
  /// (`vetClinics`) and suggested in later visits.
  final String? clinic;

  /// Vet visit details (only for: vet) – why the pet went, what the vet
  /// recommended, which medicines were given and which procedures were
  /// performed during the visit.
  final String? visitReason;
  final String? recommendations;
  final String? medicationsGiven;
  final String? proceduresPerformed;

  /// True if this is a recurring series template document (fixed).
  /// Templates are not displayed directly – they generate virtual occurrences.
  final bool isTemplate;

  /// Date keys (YYYY-MM-DD) of removed occurrences (only on the template).
  final List<String> recurrenceExceptions;

  /// Date keys (YYYY-MM-DD) of completed occurrences (only on the template).
  final List<String> recurrenceCompletions;

  /// Occurrence key → when that occurrence was actually done (only on the
  /// template). Keys without an entry were ticked by older versions.
  final Map<String, DateTime> recurrenceDoneAt;

  /// Template ID – set on virtual occurrences generated from a template.
  /// Null for regular events and for the templates themselves.
  final String? templateId;

  /// UIDs of users who can see the event (for queries). For a pet event
  /// = the pet's ownerIds; for a personal event = [creator]. Authorization
  /// in the rules is based on the pet document – this field is just a helper.
  final List<String> viewerIds;

  /// The co-owner responsible for the event – only they get its reminder
  /// (and calendar entry). Null = all of the pet's owners (also every event
  /// created before the field existed). Always null for a personal event.
  /// Whether it still counts is decided by `effectiveAssignee`
  /// (`assignment.dart`).
  final String? assigneeId;

  /// A virtual occurrence is "done" if its date is in the template's recurrenceCompletions.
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
      clinic: data['clinic'] as String?,
      visitReason: data['visitReason'] as String?,
      recommendations: data['recommendations'] as String?,
      medicationsGiven: data['medicationsGiven'] as String?,
      proceduresPerformed: data['proceduresPerformed'] as String?,
      isTemplate: data['isTemplate'] as bool? ?? false,
      recurrenceExceptions: (data['recurrenceExceptions'] as List<dynamic>?)
              ?.cast<String>() ??
          const [],
      recurrenceCompletions: (data['recurrenceCompletions'] as List<dynamic>?)
              ?.cast<String>() ??
          const [],
      recurrenceDoneAt: {
        for (final e in ((data['recurrenceDoneAt'] as Map<String, dynamic>?) ??
                const {})
            .entries)
          if (e.value is Timestamp) e.key: (e.value as Timestamp).toDate(),
      },
      templateId: data['templateId'] as String?,
      viewerIds:
          (data['viewerIds'] as List<dynamic>?)?.cast<String>() ?? const [],
      assigneeId: data['assigneeId'] as String?,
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
        'clinic': clinic,
        'visitReason': visitReason,
        'recommendations': recommendations,
        'medicationsGiven': medicationsGiven,
        'proceduresPerformed': proceduresPerformed,
        'isTemplate': isTemplate,
        'recurrenceExceptions': recurrenceExceptions,
        'recurrenceCompletions': recurrenceCompletions,
        'recurrenceDoneAt': {
          for (final e in recurrenceDoneAt.entries)
            e.key: Timestamp.fromDate(e.value),
        },
        'templateId': templateId,
        'viewerIds': viewerIds,
        'assigneeId': assigneeId,
      };

  PetEvent copyWith({
    Object? petId = _sentinel,
    String? title,
    EventType? type,
    DateTime? dateTime,
    Object? notes = _sentinel,
    Object? reminderMinutes = _sentinel,
    bool? isDone,
    Object? doneAt = _sentinel,
    int? notificationId,
    bool? isTemplate,
    List<String>? recurrenceExceptions,
    List<String>? recurrenceCompletions,
    Map<String, DateTime>? recurrenceDoneAt,
    Object? recurrence = _sentinel,
    Object? product = _sentinel,
    Object? disease = _sentinel,
    Object? clinic = _sentinel,
    Object? visitReason = _sentinel,
    Object? recommendations = _sentinel,
    Object? medicationsGiven = _sentinel,
    Object? proceduresPerformed = _sentinel,
    Object? templateId = _sentinel,
    List<String>? viewerIds,
    Object? assigneeId = _sentinel,
  }) =>
      PetEvent(
        id: id,
        userId: userId,
        petId: petId == _sentinel ? this.petId : petId as String?,
        title: title ?? this.title,
        type: type ?? this.type,
        dateTime: dateTime ?? this.dateTime,
        notes: notes == _sentinel ? this.notes : notes as String?,
        reminderMinutes: reminderMinutes == _sentinel
            ? this.reminderMinutes
            : reminderMinutes as ReminderMinutes,
        isDone: isDone ?? this.isDone,
        doneAt: doneAt == _sentinel ? this.doneAt : doneAt as DateTime?,
        notificationId: notificationId ?? this.notificationId,
        isTemplate: isTemplate ?? this.isTemplate,
        recurrenceExceptions: recurrenceExceptions ?? this.recurrenceExceptions,
        recurrenceCompletions:
            recurrenceCompletions ?? this.recurrenceCompletions,
        recurrenceDoneAt: recurrenceDoneAt ?? this.recurrenceDoneAt,
        recurrence: recurrence == _sentinel
            ? this.recurrence
            : recurrence as RecurrenceConfig?,
        product: product == _sentinel ? this.product : product as String?,
        disease: disease == _sentinel ? this.disease : disease as String?,
        clinic: clinic == _sentinel ? this.clinic : clinic as String?,
        visitReason: visitReason == _sentinel
            ? this.visitReason
            : visitReason as String?,
        recommendations: recommendations == _sentinel
            ? this.recommendations
            : recommendations as String?,
        medicationsGiven: medicationsGiven == _sentinel
            ? this.medicationsGiven
            : medicationsGiven as String?,
        proceduresPerformed: proceduresPerformed == _sentinel
            ? this.proceduresPerformed
            : proceduresPerformed as String?,
        templateId:
            templateId == _sentinel ? this.templateId : templateId as String?,
        viewerIds: viewerIds ?? this.viewerIds,
        assigneeId:
            assigneeId == _sentinel ? this.assigneeId : assigneeId as String?,
      );

  @override
  List<Object?> get props => [
        id, userId, petId, title, type, dateTime,
        notes, reminderMinutes, isDone, doneAt, notificationId, recurrence,
        product, disease, clinic, visitReason, recommendations,
        medicationsGiven, proceduresPerformed, isTemplate, recurrenceExceptions,
        recurrenceCompletions, recurrenceDoneAt, templateId, viewerIds,
        assigneeId,
      ];
}

// Sentinel to distinguish null from "don't change" in copyWith
const _sentinel = Object();
