import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'clinic_address.dart';

/// A vet clinic from the admin clinic database (`/clinics`). Vet visits
/// suggest its name; the visit screen shows its address and phone.
class VetClinic extends Equatable {
  const VetClinic({
    required this.id,
    required this.name,
    this.street,
    this.postalCode,
    this.city,
    this.phone,
    this.createdAt,
  });

  final String id;
  final String name;

  /// With its type ("ul. …", added by [formatStreet]).
  final String? street;

  /// 00-000.
  final String? postalCode;
  final String? city;
  final String? phone;
  final DateTime? createdAt;

  /// "ul. Zwycięstwa 10, 44-100 Gliwice", or null when nothing is filled in.
  String? get address {
    final a =
        formatClinicAddress(street: street, postalCode: postalCode, city: city);
    return a.isEmpty ? null : a;
  }

  factory VetClinic.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return VetClinic(
      id: doc.id,
      name: data['name'] as String,
      street: data['street'] as String?,
      postalCode: data['postalCode'] as String?,
      city: data['city'] as String?,
      phone: data['phone'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  /// The fields an edit writes (null clears one).
  Map<String, dynamic> toFirestore() => {
        'name': name,
        'street': street,
        'postalCode': postalCode,
        'city': city,
        'phone': phone,
      };

  /// Trimmed, empty → null, the address and phone in their usual form
  /// ("ul. …", 00-000, "600 100 200").
  VetClinic normalized() {
    String? clean(String? v, [String Function(String)? format]) {
      final t = v?.trim() ?? '';
      if (t.isEmpty) return null;
      return format == null ? t : format(t);
    }

    return VetClinic(
      id: id,
      name: name.trim(),
      street: clean(street, formatStreet),
      postalCode: clean(postalCode, formatPostalCode),
      city: clean(city),
      phone: clean(phone, formatPhone),
      createdAt: createdAt,
    );
  }

  @override
  List<Object?> get props => [id, name, street, postalCode, city, phone];
}
