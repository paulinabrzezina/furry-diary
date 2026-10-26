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
    this.registryLink,
    this.extraFields = const {},
    this.ownerIds = const [],
    this.invitedIds = const [],
    this.inviters = const {},
  });

  final String id;
  final String userId;
  final List<String> ownerIds;

  /// UIDs of users with a pending co-ownership invitation.
  /// The pet appears for them only after acceptance (moved to [ownerIds]).
  final List<String> invitedIds;

  /// Invitee uid → inviter e-mail, written only by the invitePetCoOwner
  /// function (read-only here, never written by the client).
  final Map<String, String> inviters;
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

  /// Full link to the pet's profile in an external registry (e.g. safe-animal.eu),
  /// usually obtained from the QR code on the tag.
  final String? registryLink;

  final Map<String, dynamic> extraFields;

  factory Pet.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    // Tolerant of malformed docs: one bad pet must not break the whole list.
    final uid = data['userId'] as String? ?? '';
    return Pet(
      id: doc.id,
      userId: uid,
      ownerIds: (data['ownerIds'] as List<dynamic>?)?.cast<String>() ?? [uid],
      invitedIds:
          (data['invitedIds'] as List<dynamic>?)?.cast<String>() ?? const [],
      name: data['name'] as String? ?? '',
      species: PetSpecies.fromString(data['species'] as String? ?? 'other'),
      photoUrl: data['photoUrl'] as String?,
      birthDate: (data['birthDate'] as Timestamp?)?.toDate(),
      sex: PetSex.fromString(data['sex'] as String?),
      breed: data['breed'] as String?,
      color: data['color'] as String?,
      coatType: data['coatType'] as String?,
      distinguishingMarks: data['distinguishingMarks'] as String?,
      chipNumber: data['chipNumber'] as String?,
      registryLink: data['registryLink'] as String?,
      extraFields: (data['extraFields'] as Map<String, dynamic>?) ?? {},
      inviters: (data['inviters'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v.toString())) ??
          const {},
    );
  }

  Map<String, dynamic> toFirestore() => {
        'userId': userId,
        'ownerIds': ownerIds.isEmpty ? [userId] : ownerIds,
        'invitedIds': invitedIds,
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
        'registryLink': registryLink,
        'extraFields': extraFields,
      };

  Pet copyWith({
    String? name,
    PetSpecies? species,
    Object? photoUrl = _sentinel,
    Object? birthDate = _sentinel,
    Object? sex = _sentinel,
    Object? breed = _sentinel,
    Object? color = _sentinel,
    Object? coatType = _sentinel,
    Object? distinguishingMarks = _sentinel,
    Object? chipNumber = _sentinel,
    Object? registryLink = _sentinel,
    Map<String, dynamic>? extraFields,
    List<String>? ownerIds,
    List<String>? invitedIds,
  }) =>
      Pet(
        id: id,
        userId: userId,
        ownerIds: ownerIds ?? this.ownerIds,
        invitedIds: invitedIds ?? this.invitedIds,
        inviters: inviters,
        name: name ?? this.name,
        species: species ?? this.species,
        photoUrl: photoUrl == _sentinel ? this.photoUrl : photoUrl as String?,
        birthDate:
            birthDate == _sentinel ? this.birthDate : birthDate as DateTime?,
        sex: sex == _sentinel ? this.sex : sex as PetSex?,
        breed: breed == _sentinel ? this.breed : breed as String?,
        color: color == _sentinel ? this.color : color as String?,
        coatType: coatType == _sentinel ? this.coatType : coatType as String?,
        distinguishingMarks: distinguishingMarks == _sentinel
            ? this.distinguishingMarks
            : distinguishingMarks as String?,
        chipNumber:
            chipNumber == _sentinel ? this.chipNumber : chipNumber as String?,
        registryLink: registryLink == _sentinel
            ? this.registryLink
            : registryLink as String?,
        extraFields: extraFields ?? this.extraFields,
      );

  @override
  List<Object?> get props => [
        id, userId, ownerIds, invitedIds, name, species, photoUrl, birthDate,
        sex, breed, color, coatType, distinguishingMarks, chipNumber,
        registryLink, extraFields, inviters,
      ];
}

const _sentinel = Object();
