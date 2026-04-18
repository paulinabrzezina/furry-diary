import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/weight_entry.dart';
import 'weight_repository.dart';

/// Pomiary wagi dla danego zwierzaka.
final weightProvider =
    StreamProvider.autoDispose.family<List<WeightEntry>, String>(
  (ref, petId) =>
      ref.watch(weightRepositoryProvider).watchWeightsForPet(petId),
);
