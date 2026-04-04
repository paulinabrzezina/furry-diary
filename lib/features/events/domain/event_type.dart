import '../../../l10n/app_localizations.dart';

enum EventType {
  vet,
  medication,
  deworming,
  vaccination,
  procedure,
  grooming,
  other;

  String label(AppLocalizations l10n) => switch (this) {
        EventType.vet => l10n.eventTypeVet,
        EventType.medication => l10n.eventTypeMedication,
        EventType.deworming => l10n.eventTypeDeworming,
        EventType.vaccination => l10n.eventTypeVaccination,
        EventType.procedure => l10n.eventTypeProcedure,
        EventType.grooming => l10n.eventTypeGrooming,
        EventType.other => l10n.eventTypeOther,
      };

  static EventType fromString(String value) =>
      EventType.values.firstWhere(
        (e) => e.name == value,
        orElse: () => EventType.other,
      );
}
