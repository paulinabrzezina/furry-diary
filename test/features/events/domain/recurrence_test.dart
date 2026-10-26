import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';

// ─── helpers ────────────────────────────────────────────────────────────────

PetEvent _template({
  String id = 'tmpl-1',
  required DateTime dateTime,
  required RecurrenceConfig recurrence,
  List<String> exceptions = const [],
  List<String> completions = const [],
}) =>
    PetEvent(
      id: id,
      userId: 'user-1',
      title: 'Test',
      type: EventType.other,
      dateTime: dateTime,
      recurrence: recurrence,
      isTemplate: true,
      recurrenceExceptions: exceptions,
      recurrenceCompletions: completions,
    );

const _daily = RecurrenceConfig(
  type: RecurrenceType.fixed,
  interval: 1,
  unit: RecurrenceUnit.days,
);

const _weekly = RecurrenceConfig(
  type: RecurrenceType.fixed,
  interval: 1,
  unit: RecurrenceUnit.weeks,
);

const _monthly = RecurrenceConfig(
  type: RecurrenceType.fixed,
  interval: 1,
  unit: RecurrenceUnit.months,
);

const _yearly = RecurrenceConfig(
  type: RecurrenceType.fixed,
  interval: 1,
  unit: RecurrenceUnit.years,
);

const _every8h = RecurrenceConfig(
  type: RecurrenceType.fixed,
  interval: 8,
  unit: RecurrenceUnit.hours,
);

// ─── tests ───────────────────────────────────────────────────────────────────

void main() {
  // ── isoDateKey ─────────────────────────────────────────────────────────────

  group('isoDateKey', () {
    test('formats date with zero-padded month and day', () {
      expect(
        RecurrenceConfig.isoDateKey(DateTime(2025, 3, 5)),
        '2025-03-05',
      );
    });

    test('formats date with two-digit month and day', () {
      expect(
        RecurrenceConfig.isoDateKey(DateTime(2025, 12, 31)),
        '2025-12-31',
      );
    });
  });

  // ── nextDate ───────────────────────────────────────────────────────────────

  group('nextDate', () {
    final base = DateTime(2025, 1, 15, 10, 0);

    test('hours – adds correct hours', () {
      expect(_every8h.nextDate(base), DateTime(2025, 1, 15, 18, 0));
    });

    test('days – adds one day', () {
      expect(_daily.nextDate(base), DateTime(2025, 1, 16, 10, 0));
    });

    test('weeks – adds seven days', () {
      expect(_weekly.nextDate(base), DateTime(2025, 1, 22, 10, 0));
    });

    test('months – same day next month', () {
      expect(_monthly.nextDate(base), DateTime(2025, 2, 15, 10, 0));
    });

    test('years – same day next year', () {
      expect(_yearly.nextDate(base), DateTime(2026, 1, 15, 10, 0));
    });

    test('months – Jan 31 clamps to the end of February (no overflow)', () {
      final jan31 = DateTime(2025, 1, 31);
      // Plain DateTime(2025, 2, 31) would normalise to 2025-03-03.
      expect(_monthly.nextDate(jan31), DateTime(2025, 2, 28));
    });
  });

  // ── generateOccurrencesForRange ────────────────────────────────────────────

  group('generateOccurrencesForRange – daily', () {
    final template = DateTime(2025, 4, 1);
    final from = DateTime(2025, 4, 10);
    final to = DateTime(2025, 4, 13);

    test('returns occurrences inside [from, to]', () {
      final dates = _daily.generateOccurrencesForRange(
        templateDateTime: template,
        from: from,
        to: to,
      );
      expect(dates, [
        DateTime(2025, 4, 10),
        DateTime(2025, 4, 11),
        DateTime(2025, 4, 12),
        DateTime(2025, 4, 13),
      ]);
    });

    test('template date inside range is included', () {
      final dates = _daily.generateOccurrencesForRange(
        templateDateTime: DateTime(2025, 4, 11),
        from: DateTime(2025, 4, 10),
        to: DateTime(2025, 4, 12),
      );
      expect(dates, contains(DateTime(2025, 4, 11)));
      expect(dates, isNot(contains(DateTime(2025, 4, 10))));
    });

    test('template date after range returns empty list', () {
      final dates = _daily.generateOccurrencesForRange(
        templateDateTime: DateTime(2025, 5, 1),
        from: from,
        to: to,
      );
      expect(dates, isEmpty);
    });

    test('skips dates listed in exceptions', () {
      final dates = _daily.generateOccurrencesForRange(
        templateDateTime: template,
        from: from,
        to: to,
        exceptions: ['2025-04-11', '2025-04-12'],
      );
      expect(dates, [DateTime(2025, 4, 10), DateTime(2025, 4, 13)]);
    });

    test('respects endDate – stops before end', () {
      final config = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
        endDate: DateTime(2025, 4, 11),
      );
      final dates = config.generateOccurrencesForRange(
        templateDateTime: template,
        from: from,
        to: to,
      );
      expect(dates, [DateTime(2025, 4, 10), DateTime(2025, 4, 11)]);
    });

    test('endDate before range returns empty list', () {
      final config = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
        endDate: DateTime(2025, 4, 5),
      );
      final dates = config.generateOccurrencesForRange(
        templateDateTime: template,
        from: from,
        to: to,
      );
      expect(dates, isEmpty);
    });
  });

  group('generateOccurrencesForRange – weekly', () {
    test('returns weekly occurrences in range', () {
      final dates = _weekly.generateOccurrencesForRange(
        templateDateTime: DateTime(2025, 4, 1),
        from: DateTime(2025, 4, 1),
        to: DateTime(2025, 4, 30),
      );
      expect(dates, [
        DateTime(2025, 4, 1),
        DateTime(2025, 4, 8),
        DateTime(2025, 4, 15),
        DateTime(2025, 4, 22),
        DateTime(2025, 4, 29),
      ]);
    });
  });

  group('generateOccurrencesForRange – monthly', () {
    test('returns monthly occurrences across year boundary', () {
      final dates = _monthly.generateOccurrencesForRange(
        templateDateTime: DateTime(2025, 11, 15),
        from: DateTime(2025, 11, 15),
        to: DateTime(2026, 2, 15),
      );
      expect(dates, [
        DateTime(2025, 11, 15),
        DateTime(2025, 12, 15),
        DateTime(2026, 1, 15),
        DateTime(2026, 2, 15),
      ]);
    });

    test('every 3 months returns correct quarters', () {
      const q = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 3,
        unit: RecurrenceUnit.months,
      );
      final dates = q.generateOccurrencesForRange(
        templateDateTime: DateTime(2025, 1, 1),
        from: DateTime(2025, 1, 1),
        to: DateTime(2025, 12, 31),
      );
      expect(dates.map((d) => d.month).toList(), [1, 4, 7, 10]);
    });
  });

  group('generateOccurrencesForRange – yearly', () {
    test('returns yearly occurrences', () {
      final dates = _yearly.generateOccurrencesForRange(
        templateDateTime: DateTime(2023, 6, 10),
        from: DateTime(2023, 6, 10),
        to: DateTime(2026, 6, 10),
      );
      expect(dates.map((d) => d.year).toList(), [2023, 2024, 2025, 2026]);
    });
  });

  group('generateOccurrencesForRange – hours', () {
    test('returns 8-hour occurrences within one day', () {
      final dates = _every8h.generateOccurrencesForRange(
        templateDateTime: DateTime(2025, 4, 10, 8, 0),
        from: DateTime(2025, 4, 10, 8, 0),
        to: DateTime(2025, 4, 10, 23, 59),
      );
      expect(dates, [
        DateTime(2025, 4, 10, 8, 0),
        DateTime(2025, 4, 10, 16, 0),
      ]);
    });
  });

  // ── nextOccurrenceFrom ─────────────────────────────────────────────────────

  group('nextOccurrenceFrom', () {
    test('returns first occurrence on or after from', () {
      final next = _daily.nextOccurrenceFrom(
        templateDateTime: DateTime(2025, 4, 1),
        from: DateTime(2025, 4, 10),
      );
      expect(next, DateTime(2025, 4, 10));
    });

    test('skips exceptions and returns the next valid date', () {
      final next = _daily.nextOccurrenceFrom(
        templateDateTime: DateTime(2025, 4, 1),
        from: DateTime(2025, 4, 10),
        exceptions: ['2025-04-10', '2025-04-11'],
      );
      expect(next, DateTime(2025, 4, 12));
    });

    test('returns null when series ended before from', () {
      final config = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
        endDate: DateTime(2025, 4, 5),
      );
      final next = config.nextOccurrenceFrom(
        templateDateTime: DateTime(2025, 4, 1),
        from: DateTime(2025, 4, 10),
      );
      expect(next, isNull);
    });
  });

  // ── generateVirtualEvents ──────────────────────────────────────────────────

  group('generateVirtualEvents', () {
    final from = DateTime(2025, 4, 10);
    final to = DateTime(2025, 4, 12);

    test('returns empty list when no templates given', () {
      expect(generateVirtualEvents(templates: [], from: from, to: to), isEmpty);
    });

    test('ignores templates without recurrence', () {
      final tmpl = PetEvent(
        id: 'tmpl-no-rec',
        userId: 'u1',
        title: 'No recurrence',
        type: EventType.other,
        dateTime: DateTime(2025, 4, 10),
        isTemplate: true,
      );
      expect(
        generateVirtualEvents(templates: [tmpl], from: from, to: to),
        isEmpty,
      );
    });

    test('generates one virtual event per occurrence date', () {
      final tmpl = _template(
        dateTime: DateTime(2025, 4, 1),
        recurrence: _daily,
      );
      final events = generateVirtualEvents(templates: [tmpl], from: from, to: to);
      expect(events.length, 3);
      expect(events.map((e) => e.dateTime).toList(), [
        DateTime(2025, 4, 10),
        DateTime(2025, 4, 11),
        DateTime(2025, 4, 12),
      ]);
    });

    test('virtual event has templateId set to template id', () {
      final tmpl = _template(
        id: 'my-template',
        dateTime: DateTime(2025, 4, 1),
        recurrence: _daily,
      );
      final events = generateVirtualEvents(templates: [tmpl], from: from, to: to);
      expect(events.every((e) => e.templateId == 'my-template'), isTrue);
    });

    test('virtual event has isTemplate = false', () {
      final tmpl = _template(
        dateTime: DateTime(2025, 4, 1),
        recurrence: _daily,
      );
      final events = generateVirtualEvents(templates: [tmpl], from: from, to: to);
      expect(events.every((e) => !e.isTemplate), isTrue);
    });

    test('marks virtual event as done when date key in completions', () {
      final tmpl = _template(
        dateTime: DateTime(2025, 4, 1),
        recurrence: _daily,
        completions: ['2025-04-11'],
      );
      final events = generateVirtualEvents(templates: [tmpl], from: from, to: to);
      final apr11 = events.firstWhere((e) => e.dateTime == DateTime(2025, 4, 11));
      final apr10 = events.firstWhere((e) => e.dateTime == DateTime(2025, 4, 10));
      expect(apr11.isDone, isTrue);
      expect(apr10.isDone, isFalse);
    });

    test('excludes dates listed in recurrenceExceptions', () {
      final tmpl = _template(
        dateTime: DateTime(2025, 4, 1),
        recurrence: _daily,
        exceptions: ['2025-04-11'],
      );
      final events = generateVirtualEvents(templates: [tmpl], from: from, to: to);
      expect(events.length, 2);
      expect(events.map((e) => e.dateTime), isNot(contains(DateTime(2025, 4, 11))));
    });

    test('merges virtual events from multiple templates', () {
      final tmpl1 = _template(
        id: 'tmpl-1',
        dateTime: DateTime(2025, 4, 10),
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 2,
          unit: RecurrenceUnit.days,
        ),
      );
      final tmpl2 = _template(
        id: 'tmpl-2',
        dateTime: DateTime(2025, 4, 11),
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 2,
          unit: RecurrenceUnit.days,
        ),
      );
      final events = generateVirtualEvents(
        templates: [tmpl1, tmpl2],
        from: from,
        to: to,
      );
      expect(events.where((e) => e.templateId == 'tmpl-1').length, 2);
      expect(events.where((e) => e.templateId == 'tmpl-2').length, 1);
    });
  });
}
