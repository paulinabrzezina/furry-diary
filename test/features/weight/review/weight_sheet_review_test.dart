import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/weight/data/weight_repository.dart';
import 'package:furry_diary/features/weight/presentation/weight_section.dart';

import '../../../helpers/widget_test_helpers.dart';

/// Review tests: input parsing of the add-measurement sheet.
void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() => firestore = FakeFirebaseFirestore());

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(buildTestApp(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAddWeightSheet(context, 'pet-1'),
            child: const Text('open'),
          ),
        ),
      ),
      overrides: [
        weightRepositoryProvider.overrideWithValue(WeightRepository(
          firestore: firestore,
          auth: MockFirebaseAuth(
              signedIn: true, mockUser: MockUser(uid: 'u1')),
        )),
      ],
      locale: const Locale('pl'),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<List<double>> savedWeights() async => [
        for (final d in (await firestore
                .collection(AppConstants.weightsCollection)
                .get())
            .docs)
          (d.data()['weight'] as num).toDouble()
      ];

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextFormField).first, text);
    await tester.tap(find.text('Zapisz').last);
    await tester.pumpAndSettle();
  }

  testWidgets('a decimal comma is accepted ("4,25" → 4.25 kg)',
      (tester) async {
    await openSheet(tester);
    await submit(tester, '4,25');
    expect(await savedWeights(), [4.25]);
  });

  // Regression (was a bug): "NaN" passes the validator (NaN <= 0 and NaN > 200 are both false)
  testWidgets('"NaN" (pasted / hardware keyboard) is rejected', (tester) async {
    await openSheet(tester);
    await submit(tester, 'NaN');
    expect(await savedWeights(), isEmpty);
  });
}
