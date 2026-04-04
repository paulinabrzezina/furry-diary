import '../../../l10n/app_localizations.dart';

enum PetSex {
  male,
  female;

  String label(AppLocalizations l10n) => switch (this) {
        PetSex.male => l10n.petSexMale,
        PetSex.female => l10n.petSexFemale,
      };

  static PetSex? fromString(String? value) => switch (value) {
        'male' => PetSex.male,
        'female' => PetSex.female,
        _ => null,
      };
}
