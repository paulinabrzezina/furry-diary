import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../domain/pet_model.dart';
import 'pet_repository.dart';

/// Szczegóły zwierzaka po ID.
final petDetailProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

/// Wydarzenia przypisane do zwierzaka.
final petEventsProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, String>((ref, petId) =>
        ref.watch(eventRepositoryProvider).watchEventsForPet(petId));

/// Zwierzak do edycji w formularzu.
final petForEditProvider =
    StreamProvider.autoDispose.family<Pet?, String?>((ref, petId) {
  if (petId == null) return Stream.value(null);
  return ref.watch(petRepositoryProvider).watchPet(petId);
});
