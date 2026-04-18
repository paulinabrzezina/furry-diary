import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'pet_sex.dart';
import 'pet_species.dart';

class Pet extends Equatable {
  const Pet({
    required this.id,
    required this.userId,
    required this.name,
    required this.species,
    this.photoUrl,
    this.birthDate,
    this.sex,
    this.breed,
    this.color,
    this.coatType,
    this.distinguishingMarks,
    this.chipNumber,
    this.extraFields = const {},
    this.ownerIds = const [],
  });

  final String id;
  final String userId;
  final List<String> ownerIds;
  final String name;
  final PetSpecies species;
  final String? photoUrl;
  final DateTime? birthDate;
  final PetSex? sex;
  final String? breed;
  final String? color;
  final String? coatType;
  final String? distinguishingMarks;
  final String? chipNumber;
  final Map<String, dynamic> extraFields;

  factory Pet.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final uid = data['userId'] as String;
    return Pet(
      id: doc.id,
      userId: uid,
      ownerIds: (data['ownerIds'] as List<dynamic>?)?.cast<String>() ?? [uid],
      name: data['name'] as String,
      species: PetSpecies.fromString(data['species'] as String? ?? 'other'),
      photoUrl: data['photoUrl'] as String?,
      birthDate: (data['birthDate'] as Timestamp?)?.toDate(),
      sex: PetSex.fromString(data['sex'] as String?),
      breed: data['breed'] as String?,
      color: data['color'] as String?,
      coatType: data['coatType'] as String?,
      distinguishingMarks:
          (data['distinguishingMarks'] ?? data['notes']) as String?,
      chipNumber: data['chipNumber'] as String?,
      extraFields: (data['extraFields'] as Map<String, dynamic>?) ?? {},
    );
  }

  Map<String, dynamic> toFirestore() => {
        'userId': userId,
        'ownerIds': ownerIds.isEmpty ? [userId] : ownerIds,
        'name': name,
        'species': species.name,
        'photoUrl': photoUrl,
        'birthDate':
            birthDate != null ? Timestamp.fromDate(birthDate!) : null,
        'sex': sex?.name,
        'breed': breed,
        'color': color,
        'coatType': coatType,
        'distinguishingMarks': distinguishingMarks,
        'chipNumber': chipNumber,
        'extraFields': extraFields,
      };

  Pet copyWith({
    String? name,
    PetSpecies? species,
    String? photoUrl,
    DateTime? birthDate,
    Object? sex = _sentinel,
    String? breed,
    String? color,
    String? coatType,
    String? distinguishingMarks,
    String? chipNumber,
    Map<String, dynamic>? extraFields,
    List<String>? ownerIds,
  }) =>
      Pet(
        id: id,
        userId: userId,
        ownerIds: ownerIds ?? this.ownerIds,
        name: name ?? this.name,
        species: species ?? this.species,
        photoUrl: photoUrl ?? this.photoUrl,
        birthDate: birthDate ?? this.birthDate,
        sex: sex == _sentinel ? this.sex : sex as PetSex?,
        breed: breed ?? this.breed,
        color: color ?? this.color,
        coatType: coatType ?? this.coatType,
        distinguishingMarks: distinguishingMarks ?? this.distinguishingMarks,
        chipNumber: chipNumber ?? this.chipNumber,
        extraFields: extraFields ?? this.extraFields,
      );

  @override
  List<Object?> get props => [
        id, userId, ownerIds, name, species, photoUrl, birthDate,
        sex, breed, color, coatType, distinguishingMarks, chipNumber,
        extraFields,
      ];
}

const _sentinel = Object();
