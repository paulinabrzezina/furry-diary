import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

enum PetSpecies {
  cat,
  dog,
  rabbit,
  hamster,
  other;

  String label(AppLocalizations l10n) => switch (this) {
        PetSpecies.cat => l10n.petSpeciesCat,
        PetSpecies.dog => l10n.petSpeciesDog,
        PetSpecies.rabbit => l10n.petSpeciesRabbit,
        PetSpecies.hamster => l10n.petSpeciesHamster,
        PetSpecies.other => l10n.petSpeciesOther,
      };

  String get emoji => switch (this) {
        PetSpecies.cat => '🐱',
        PetSpecies.dog => '🐶',
        PetSpecies.rabbit => '🐰',
        PetSpecies.hamster => '🐹',
        PetSpecies.other => '🐾',
      };

  String? get svgAsset => switch (this) {
        PetSpecies.cat => 'assets/images/species/cat.svg',
        PetSpecies.dog => 'assets/images/species/dog.svg',
        PetSpecies.rabbit => 'assets/images/species/rabbit.svg',
        PetSpecies.hamster => 'assets/images/species/hamster.svg',
        PetSpecies.other => 'assets/icons/paw.svg',
      };

  Color get color => switch (this) {
        PetSpecies.cat => const Color(0xFF3D7DD8),
        PetSpecies.dog => const Color(0xFF4CAF82),
        PetSpecies.rabbit => const Color(0xFFE07B54),
        PetSpecies.hamster => const Color(0xFFD4A843),
        PetSpecies.other => const Color(0xFF78909C),
      };

  static PetSpecies fromString(String value) =>
      PetSpecies.values.firstWhere(
        (e) => e.name == value,
        orElse: () => PetSpecies.other,
      );
}
