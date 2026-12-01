import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../domain/event_model.dart';
import 'event_repository.dart';

/// Pet associated with the event (for the detail view).
final eventPetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

/// Event by ID (for the detail view).
/// No autoDispose – it must stay alive the whole time the detail is on the stack,
/// including when the edit screen is on top (otherwise it loses the stream data).
final eventByIdProvider =
    StreamProvider.family<PetEvent?, String>((ref, eventId) =>
        ref.watch(eventRepositoryProvider).watchEvent(eventId));

/// List of pets for the event form.
final petsForFormProvider = StreamProvider.autoDispose<List<Pet>>(
  (ref) => ref.watch(petRepositoryProvider).watchPets(),
);

/// Recent events (for product suggestions in the form) – from the
/// recent-days window, without templates, descending by date.
final recentEventsProvider =
    Provider.autoDispose<AsyncValue<List<PetEvent>>>((ref) {
  return ref.watch(recentVisibleEventsProvider).whenData((events) {
    final list = events.where((e) => !e.isTemplate).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    return list.take(200).toList();
  });
});

/// Vet clinics the user saved visits with (profile `vetClinics`) – suggested
/// in the event form together with the admin clinic database.
final rememberedVetClinicsProvider =
    StreamProvider.autoDispose<List<String>>((ref) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return Stream.value(const []);
  return ref.watch(eventRepositoryProvider).watchVetClinics();
});
