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

  static PetSpecies fromString(String value) =>
      PetSpecies.values.firstWhere(
        (e) => e.name == value,
        orElse: () => PetSpecies.other,
      );
}
