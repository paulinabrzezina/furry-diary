import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'user_role.dart';

class AppUser extends Equatable {
  const AppUser({
    required this.id,
    required this.email,
    this.displayName,
    this.role = UserRole.user,
    this.createdAt,
  });

  final String id;
  final String email;
  final String? displayName;
  final UserRole role;
  final DateTime? createdAt;

  bool get isAdmin => role == UserRole.admin;

  factory AppUser.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return AppUser(
      id: doc.id,
      email: data['email'] as String? ?? '',
      displayName: data['displayName'] as String?,
      role: UserRole.fromString(data['role'] as String? ?? 'user'),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'email': email,
        'displayName': displayName,
        'role': role.name,
        'createdAt': createdAt != null
            ? Timestamp.fromDate(createdAt!)
            : FieldValue.serverTimestamp(),
      };

  AppUser copyWith({
    String? email,
    Object? displayName = _sentinel,
    UserRole? role,
    DateTime? createdAt,
  }) =>
      AppUser(
        id: id,
        email: email ?? this.email,
        displayName:
            displayName == _sentinel ? this.displayName : displayName as String?,
        role: role ?? this.role,
        createdAt: createdAt ?? this.createdAt,
      );

  @override
  List<Object?> get props => [id, email, displayName, role, createdAt];
}

// Sentinel to distinguish null from "don't change" in copyWith
const _sentinel = Object();
