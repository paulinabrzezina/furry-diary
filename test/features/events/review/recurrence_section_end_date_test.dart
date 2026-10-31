import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/features/events/presentation/recurrence_section.dart';
import 'package:furry_diary/l10n/app_localizations.dart';

// The series end-date picker when the stored end date is already in the past
// (an ended series, or "delete from here" on an overdue occurrence).

void main() {
  Future<void> pumpSection(WidgetTester tester, DateTime endDate) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RecurrenceSection(
            value: RecurrenceConfig(
              type: RecurrenceType.fixed,
              interval: 1,
              unit: RecurrenceUnit.days,
              endDate: endDate,
            ),
            onChanged: (_) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  // Regression (was a bug): showDatePicker gets initialDate = the past end date but
  // firstDate = now – asserts "initialDate must be on or after firstDate".
  testWidgets('extending a series whose end date has passed opens the picker',
      (tester) async {
    final now = DateTime.now();
    final past = DateTime(now.year, now.month, now.day - 3);
    await pumpSection(tester, past);

    final label = DateFormat('d.MM.yyyy').format(past);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('a future end date opens the picker', (tester) async {
    final now = DateTime.now();
    final future = DateTime(now.year, now.month, now.day + 10);
    await pumpSection(tester, future);

    final label = DateFormat('d.MM.yyyy').format(future);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });
}
