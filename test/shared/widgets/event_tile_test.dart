import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/l10n/app_localizations.dart';
import 'package:furry_diary/shared/widgets/event_tile.dart';

// The pet's history shows the medications given at a vet visit.
void main() {
  PetEvent visit({EventType type = EventType.vet}) => PetEvent(
        id: 'e1',
        userId: 'user-1',
        petId: 'p1',
        title: 'Checkup',
        type: type,
        dateTime: DateTime(2026, 1, 1, 9),
        isDone: true,
        medicationsGiven: 'Metacam',
        proceduresPerformed: 'Dental cleaning',
        viewerIds: const ['user-1'],
      );

  Future<void> show(WidgetTester tester, PetEvent event,
      {bool showVisitDetails = true}) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: AppEventTile(
            event: event,
            showPhoto: false,
            muted: true,
            showVisitDetails: showVisitDetails,
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('a vet visit in the history shows the medications and procedures',
      (tester) async {
    await show(tester, visit());
    expect(find.text('Medications given: Metacam'), findsOneWidget);
    expect(find.text('Procedures performed: Dental cleaning'), findsOneWidget);
  });

  testWidgets('other lists leave them out', (tester) async {
    await show(tester, visit(), showVisitDetails: false);
    expect(find.textContaining('Metacam'), findsNothing);
    expect(find.textContaining('Dental'), findsNothing);
  });

  testWidgets('a value left on a non-vet event is not shown', (tester) async {
    await show(tester, visit(type: EventType.other));
    expect(find.textContaining('Metacam'), findsNothing);
    expect(find.textContaining('Dental'), findsNothing);
  });
}
