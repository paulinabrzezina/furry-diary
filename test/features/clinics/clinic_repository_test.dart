import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/clinics/data/clinic_repository.dart';
import 'package:furry_diary/features/clinics/domain/vet_clinic.dart';

// The vet clinic database (/clinics), kept by the admin.
void main() {
  late FakeFirebaseFirestore firestore;
  late ClinicRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = ClinicRepository(firestore: firestore);
  });

  test('a clinic is stored with its address and phone, normalized', () async {
    await repo.addClinic(const VetClinic(
      id: '',
      name: ' Vetka ',
      street: ' Zwycięstwa 10 ',
      postalCode: '44100',
      city: ' Gliwice ',
      phone: '600100200',
    ));
    final clinic = (await repo.watchAll().first).single;
    expect(clinic.name, 'Vetka');
    expect(clinic.street, 'ul. Zwycięstwa 10');
    expect(clinic.postalCode, '44-100');
    expect(clinic.city, 'Gliwice');
    expect(clinic.phone, '600 100 200');
    expect(clinic.address, 'ul. Zwycięstwa 10, 44-100 Gliwice');
    // In its own collection, not among the products.
    expect(
        (await firestore.collection(AppConstants.productsCollection).get())
            .docs,
        isEmpty);
  });

  test('editing replaces the details, an emptied field is cleared', () async {
    await repo.addClinic(const VetClinic(
        id: '', name: 'Vetka', street: 'Zwycięstwa 10', phone: '600100200'));
    final clinic = (await repo.watchAll().first).single;
    await repo.updateClinic(VetClinic(
        id: clinic.id, name: 'Vetka', street: 'al. Korfantego 2', phone: ''));
    final updated = (await repo.watchAll().first).single;
    expect(updated.street, 'al. Korfantego 2');
    expect(updated.phone, isNull);
  });

  test('listed by name, ignoring case', () async {
    for (final name in ['vetka', 'Animal Care', 'Zoo Vet']) {
      await repo.addClinic(VetClinic(id: '', name: name));
    }
    expect((await repo.watchAll().first).map((c) => c.name),
        ['Animal Care', 'vetka', 'Zoo Vet']);
  });

  test('deleted', () async {
    await repo.addClinic(const VetClinic(id: '', name: 'Vetka'));
    await repo.deleteClinic((await repo.watchAll().first).single.id);
    expect(await repo.watchAll().first, isEmpty);
  });
}
