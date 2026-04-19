import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../domain/event_model.dart';
import 'event_repository.dart';

/// Zwierzak powiązany z wydarzeniem (do widoku szczegółów).
final eventPetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

/// Wydarzenie po ID (do widoku szczegółów).
/// Bez autoDispose — musi żyć przez cały czas gdy szczegóły są na stosie,
/// w tym gdy ekran edycji jest na wierzchu (inaczej straci dane ze streamu).
final eventByIdProvider =
    StreamProvider.family<PetEvent?, String>((ref, eventId) =>
        ref.watch(eventRepositoryProvider).watchEvent(eventId));

/// Lista zwierząt do formularza wydarzenia.
final petsForFormProvider = StreamProvider.autoDispose<List<Pet>>(
  (ref) => ref.watch(petRepositoryProvider).watchPets(),
);

/// Ostatnie wydarzenia (do podpowiedzi w formularzu).
final recentEventsProvider = StreamProvider.autoDispose<List<PetEvent>>(
  (ref) => ref.watch(eventRepositoryProvider).watchRecentEvents(),
);
