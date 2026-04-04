import '../../../l10n/app_localizations.dart';

enum PetSpecies {
  cat,
  dog,
  rabbit,
  other;

  String label(AppLocalizations l10n) => switch (this) {
        PetSpecies.cat => l10n.petSpeciesCat,
        PetSpecies.dog => l10n.petSpeciesDog,
        PetSpecies.rabbit => l10n.petSpeciesRabbit,
        PetSpecies.other => l10n.petSpeciesOther,
      };

  String get emoji => switch (this) {
        PetSpecies.cat => '🐱',
        PetSpecies.dog => '🐶',
        PetSpecies.rabbit => '🐰',
        PetSpecies.other => '🐾',
      };

  static PetSpecies fromString(String value) =>
      PetSpecies.values.firstWhere(
        (e) => e.name == value,
        orElse: () => PetSpecies.other,
      );
}
