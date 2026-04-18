import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

enum PetSpecies {
  cat,
  dog,
  rabbit,
  hamster;

  String label(AppLocalizations l10n) => switch (this) {
        PetSpecies.cat => l10n.petSpeciesCat,
        PetSpecies.dog => l10n.petSpeciesDog,
        PetSpecies.rabbit => l10n.petSpeciesRabbit,
        PetSpecies.hamster => l10n.petSpeciesHamster,
      };

  String get emoji => switch (this) {
        PetSpecies.cat => '🐱',
        PetSpecies.dog => '🐶',
        PetSpecies.rabbit => '🐰',
        PetSpecies.hamster => '🐹',
      };

  String? get svgAsset => switch (this) {
        PetSpecies.cat => 'assets/images/species/cat.svg',
        PetSpecies.dog => 'assets/images/species/dog.svg',
        PetSpecies.rabbit => 'assets/images/species/rabbit.svg',
        PetSpecies.hamster => 'assets/images/species/hamster.svg',
      };

  Color get color => switch (this) {
        PetSpecies.cat => const Color(0xFF6A1B9A),
        PetSpecies.dog => const Color(0xFF1A5DAD),
        PetSpecies.rabbit => const Color(0xFF1A8070),
        PetSpecies.hamster => const Color(0xFFCC3399),
      };

  LinearGradient get gradient => switch (this) {
        PetSpecies.cat => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE1BEE7), Color(0xFF6A1B9A)],
          ),
        PetSpecies.dog => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFBDD8F5), Color(0xFF1A5DAD)],
          ),
        PetSpecies.rabbit => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFC0EAE0), Color(0xFF1A8070)],
          ),
        PetSpecies.hamster => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFD0F0), Color(0xFFCC3399)],
          ),
      };

  static PetSpecies fromString(String value) =>
      PetSpecies.values.firstWhere(
        (e) => e.name == value,
        orElse: () => PetSpecies.cat,
      );
}
