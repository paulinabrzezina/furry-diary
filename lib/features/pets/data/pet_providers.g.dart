// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pet_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$petOwnerEmailsHash() => r'9e4b2c1b83269a735b148e06bc6786d0f75aed1b';

/// Copied from Dart SDK
class _SystemHash {
  _SystemHash._();

  static int combine(int hash, int value) {
    // ignore: parameter_assignments
    hash = 0x1fffffff & (hash + value);
    // ignore: parameter_assignments
    hash = 0x1fffffff & (hash + ((0x0007ffff & hash) << 10));
    return hash ^ (hash >> 6);
  }

  static int finish(int hash) {
    // ignore: parameter_assignments
    hash = 0x1fffffff & (hash + ((0x03ffffff & hash) << 3));
    // ignore: parameter_assignments
    hash = hash ^ (hash >> 11);
    return 0x1fffffff & (hash + ((0x00003fff & hash) << 15));
  }
}

/// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
/// the event's assignee field. Empty while unknown or unreadable (e.g. the
/// caller just left the pet), never an error: the UI then says "Co-owner".
/// The first watch of a pet by a signed-in user in a session asks the server
/// to re-read them (pets shared before they existed, changed e-mails) – the
/// snapshot then brings the result.
///
/// Copied from [petOwnerEmails].
@ProviderFor(petOwnerEmails)
const petOwnerEmailsProvider = PetOwnerEmailsFamily();

/// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
/// the event's assignee field. Empty while unknown or unreadable (e.g. the
/// caller just left the pet), never an error: the UI then says "Co-owner".
/// The first watch of a pet by a signed-in user in a session asks the server
/// to re-read them (pets shared before they existed, changed e-mails) – the
/// snapshot then brings the result.
///
/// Copied from [petOwnerEmails].
class PetOwnerEmailsFamily extends Family<AsyncValue<Map<String, String>>> {
  /// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
  /// the event's assignee field. Empty while unknown or unreadable (e.g. the
  /// caller just left the pet), never an error: the UI then says "Co-owner".
  /// The first watch of a pet by a signed-in user in a session asks the server
  /// to re-read them (pets shared before they existed, changed e-mails) – the
  /// snapshot then brings the result.
  ///
  /// Copied from [petOwnerEmails].
  const PetOwnerEmailsFamily();

  /// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
  /// the event's assignee field. Empty while unknown or unreadable (e.g. the
  /// caller just left the pet), never an error: the UI then says "Co-owner".
  /// The first watch of a pet by a signed-in user in a session asks the server
  /// to re-read them (pets shared before they existed, changed e-mails) – the
  /// snapshot then brings the result.
  ///
  /// Copied from [petOwnerEmails].
  PetOwnerEmailsProvider call(
    String petId,
  ) {
    return PetOwnerEmailsProvider(
      petId,
    );
  }

  @override
  PetOwnerEmailsProvider getProviderOverride(
    covariant PetOwnerEmailsProvider provider,
  ) {
    return call(
      provider.petId,
    );
  }

  static const Iterable<ProviderOrFamily>? _dependencies = null;

  @override
  Iterable<ProviderOrFamily>? get dependencies => _dependencies;

  static const Iterable<ProviderOrFamily>? _allTransitiveDependencies = null;

  @override
  Iterable<ProviderOrFamily>? get allTransitiveDependencies =>
      _allTransitiveDependencies;

  @override
  String? get name => r'petOwnerEmailsProvider';
}

/// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
/// the event's assignee field. Empty while unknown or unreadable (e.g. the
/// caller just left the pet), never an error: the UI then says "Co-owner".
/// The first watch of a pet by a signed-in user in a session asks the server
/// to re-read them (pets shared before they existed, changed e-mails) – the
/// snapshot then brings the result.
///
/// Copied from [petOwnerEmails].
class PetOwnerEmailsProvider
    extends AutoDisposeStreamProvider<Map<String, String>> {
  /// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
  /// the event's assignee field. Empty while unknown or unreadable (e.g. the
  /// caller just left the pet), never an error: the UI then says "Co-owner".
  /// The first watch of a pet by a signed-in user in a session asks the server
  /// to re-read them (pets shared before they existed, changed e-mails) – the
  /// snapshot then brings the result.
  ///
  /// Copied from [petOwnerEmails].
  PetOwnerEmailsProvider(
    String petId,
  ) : this._internal(
          (ref) => petOwnerEmails(
            ref as PetOwnerEmailsRef,
            petId,
          ),
          from: petOwnerEmailsProvider,
          name: r'petOwnerEmailsProvider',
          debugGetCreateSourceHash:
              const bool.fromEnvironment('dart.vm.product')
                  ? null
                  : _$petOwnerEmailsHash,
          dependencies: PetOwnerEmailsFamily._dependencies,
          allTransitiveDependencies:
              PetOwnerEmailsFamily._allTransitiveDependencies,
          petId: petId,
        );

  PetOwnerEmailsProvider._internal(
    super._createNotifier, {
    required super.name,
    required super.dependencies,
    required super.allTransitiveDependencies,
    required super.debugGetCreateSourceHash,
    required super.from,
    required this.petId,
  }) : super.internal();

  final String petId;

  @override
  Override overrideWith(
    Stream<Map<String, String>> Function(PetOwnerEmailsRef provider) create,
  ) {
    return ProviderOverride(
      origin: this,
      override: PetOwnerEmailsProvider._internal(
        (ref) => create(ref as PetOwnerEmailsRef),
        from: from,
        name: null,
        dependencies: null,
        allTransitiveDependencies: null,
        debugGetCreateSourceHash: null,
        petId: petId,
      ),
    );
  }

  @override
  AutoDisposeStreamProviderElement<Map<String, String>> createElement() {
    return _PetOwnerEmailsProviderElement(this);
  }

  @override
  bool operator ==(Object other) {
    return other is PetOwnerEmailsProvider && other.petId == petId;
  }

  @override
  int get hashCode {
    var hash = _SystemHash.combine(0, runtimeType.hashCode);
    hash = _SystemHash.combine(hash, petId.hashCode);

    return _SystemHash.finish(hash);
  }
}

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
mixin PetOwnerEmailsRef on AutoDisposeStreamProviderRef<Map<String, String>> {
  /// The parameter `petId` of this provider.
  String get petId;
}

class _PetOwnerEmailsProviderElement
    extends AutoDisposeStreamProviderElement<Map<String, String>>
    with PetOwnerEmailsRef {
  _PetOwnerEmailsProviderElement(super.provider);

  @override
  String get petId => (origin as PetOwnerEmailsProvider).petId;
}
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
