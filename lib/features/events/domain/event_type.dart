import 'package:flutter/material.dart';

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

  Color get color => switch (this) {
        EventType.vet        => const Color(0xFFE06060), // pudrowa czerwień
        EventType.medication => const Color(0xFFE8953C), // pudrowa oranż
        EventType.vaccination => const Color(0xFF6092D4), // pudrowy niebieski
        EventType.procedure  => const Color(0xFF9274C8), // pudrowy fiolet
        EventType.deworming  => const Color(0xFF48AE9C), // pudrowy zielony
        EventType.grooming   => const Color(0xFFCE6E8E), // pudrowa różowość
        EventType.other      => const Color(0xFF96A8B8), // chłodna szarość
      };

  static EventType fromString(String value) =>
      EventType.values.firstWhere(
        (e) => e.name == value,
        orElse: () => EventType.other,
      );
}
