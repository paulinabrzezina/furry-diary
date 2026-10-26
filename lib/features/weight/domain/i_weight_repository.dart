import 'weight_entry.dart';

abstract class IWeightRepository {
  Stream<List<WeightEntry>> watchWeightsForPet(String petId);

  Future<void> addWeight({
    required String petId,
    required double weight,
    required DateTime date,
    String? note,
  });

  Future<void> updateWeight({
    required String id,
    required double weight,
    required DateTime date,
    String? note,
  });

  Future<void> deleteWeight(String id);
}
