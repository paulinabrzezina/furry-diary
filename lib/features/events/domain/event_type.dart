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

  IconData get icon => switch (this) {
        EventType.vet        => Icons.local_hospital_outlined,
        EventType.medication => Icons.medication_outlined,
        EventType.vaccination => Icons.vaccines_outlined,
        EventType.procedure  => Icons.medical_services_outlined,
        EventType.deworming  => Icons.bug_report_outlined,
        EventType.grooming   => Icons.content_cut_outlined,
        EventType.other      => Icons.event_note_outlined,
      };

  Color get color => switch (this) {
        EventType.vet        => const Color(0xFF3D9B8F), // morski/teal
        EventType.medication => const Color(0xFFE8953C), // oranż
        EventType.vaccination => const Color(0xFF6BAE75), // zielony
        EventType.procedure  => const Color(0xFF9274C8), // fiolet
        EventType.deworming  => const Color(0xFFD4A843), // bursztyn
        EventType.grooming   => const Color(0xFFCE6E8E), // różowy
        EventType.other      => const Color(0xFF96A8B8), // szary
      };

  static EventType fromString(String value) =>
      EventType.values.firstWhere(
        (e) => e.name == value,
        orElse: () => EventType.other,
      );
}
