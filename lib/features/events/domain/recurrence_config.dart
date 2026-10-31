import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../../../l10n/app_localizations.dart';

enum RecurrenceType {
  fixed,     // next from the original event date
  afterDone, // next from the moment it's marked as done
}

enum RecurrenceUnit {
  hours,
  days,
  weeks,
  months,
  years;

  String label(AppLocalizations l10n) => switch (this) {
        RecurrenceUnit.hours => l10n.recurrenceUnitHours,
        RecurrenceUnit.days => l10n.recurrenceUnitDays,
        RecurrenceUnit.weeks => l10n.recurrenceUnitWeeks,
        RecurrenceUnit.months => l10n.recurrenceUnitMonths,
        RecurrenceUnit.years => l10n.recurrenceUnitYears,
      };

  static RecurrenceUnit fromString(String s) =>
      RecurrenceUnit.values.firstWhere((e) => e.name == s,
          orElse: () => RecurrenceUnit.days);
}

class RecurrenceConfig extends Equatable {
  const RecurrenceConfig({
    required this.type,
    required this.interval,
    required this.unit,
    this.endDate,
  });

  final RecurrenceType type;
  final int interval;

  /// Interval used for date math – never below 1. A stored 0 (older app
  /// versions accepted it) would otherwise loop forever or divide by zero.
  int get _step => interval < 1 ? 1 : interval;
  final RecurrenceUnit unit;

  /// Optional series end date (null = no end).
  ///
  /// A value at local midnight (what the date picker produces) means "up to
  /// and including that whole day". Any other value is an exact cut-off –
  /// `deleteSeriesFromDate` stores the moment just before the first removed
  /// occurrence, so an hourly series keeps the doses earlier that day.
  final DateTime? endDate;

  /// Date key in YYYY-MM-DD format – used for exceptions and completions.
  static String isoDateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Key identifying ONE occurrence in `recurrenceCompletions` /
  /// `recurrenceExceptions`. Day-based series use the date; hourly series need
  /// the time too – with a date-only key, ticking off the 08:00 dose of an
  /// "every 8 h" series also ticked off 16:00 and 00:00.
  ///
  /// The hour repeated when the clocks go back (DST end) occurs twice with
  /// the same wall-clock time; its second instance gets a `b` suffix, or
  /// ticking off one of the two doses ticked off both.
  String occurrenceKey(DateTime dt) => unit == RecurrenceUnit.hours
      ? '${isoDateKey(dt)}T${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}'
          '${_isRepeatedWallTime(dt) ? 'b' : ''}'
      : isoDateKey(dt);

  /// Whether the same wall-clock time already occurred an hour earlier, i.e.
  /// [dt] is the second instance of the hour repeated at the DST end.
  static bool _isRepeatedWallTime(DateTime dt) {
    if (dt.isUtc) return false;
    final before = dt.subtract(const Duration(hours: 1));
    return before.day == dt.day &&
        before.hour == dt.hour &&
        before.minute == dt.minute;
  }

  /// The occurrence moment an [occurrenceKey] stands for: the exact time for
  /// an hourly key, the template's time of day for a date-only key. Null for
  /// a malformed key.
  static DateTime? dateTimeFromKey(String key, DateTime templateDateTime) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2})(b)?)?$')
        .firstMatch(key);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i)!);
    if (m.group(4) == null) {
      return DateTime(g(1), g(2), g(3), templateDateTime.hour,
          templateDateTime.minute);
    }
    final local = DateTime(g(1), g(2), g(3), g(4), g(5));
    // An ambiguous wall time resolves to either instance – pick the asked one.
    final later = local.add(const Duration(hours: 1));
    final laterIsRepeat = _isRepeatedWallTime(later);
    if (m.group(6) != null) return laterIsRepeat ? later : local;
    return _isRepeatedWallTime(local)
        ? local.subtract(const Duration(hours: 1))
        : local;
  }

  /// When the occurrence at [dt] was done, from a template's
  /// `recurrenceDoneAt` (legacy whole-day keys of hourly series included).
  DateTime? doneAtFor(Map<String, DateTime> doneAt, DateTime dt) =>
      doneAt[occurrenceKey(dt)] ?? doneAt[isoDateKey(dt)];

  /// Whether [keys] marks the occurrence at [dt]. For hourly series a legacy
  /// date-only key (written by older versions) still matches the whole day.
  bool keyListContains(List<String> keys, DateTime dt) =>
      keys.contains(occurrenceKey(dt)) ||
      (unit == RecurrenceUnit.hours && keys.contains(isoDateKey(dt)));

  /// Exclusive upper bound derived from [endDate] (see its doc), or null.
  DateTime? get _endExclusive {
    final e = endDate;
    if (e == null) return null;
    final isMidnight = e.hour == 0 && e.minute == 0 && e.second == 0 &&
        e.millisecond == 0 && e.microsecond == 0;
    return isMidnight
        ? DateTime(e.year, e.month, e.day + 1)
        : e.add(const Duration(microseconds: 1));
  }

  /// Whether [dt] is past the end of the series.
  bool isAfterEnd(DateTime dt) {
    final end = _endExclusive;
    return end != null && !dt.isBefore(end);
  }

  /// Day-of-month clamped to the target month's length (31 Jan + 1 month →
  /// 28/29 Feb, not 3 Mar).
  static DateTime _clampedDate(
      int year, int month, int day, int hour, int minute) {
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day > lastDay ? lastDay : day, hour, minute);
  }

  /// The n-th occurrence (n = 0 is the template itself), always computed from
  /// the template – never step by step, so nothing drifts:
  /// - days/weeks use calendar days, keeping the wall-clock time across DST
  ///   (`Duration(days: 1)` is 24 h and moved an 08:00 dose to 07:00/09:00),
  /// - months/years clamp the day to the month length.
  /// Hours are real elapsed time (a dose every 8 h stays 8 h apart).
  DateTime _nth(DateTime t, int n) => switch (unit) {
        RecurrenceUnit.hours => t.add(Duration(hours: _step * n)),
        RecurrenceUnit.days =>
          DateTime(t.year, t.month, t.day + _step * n, t.hour, t.minute),
        RecurrenceUnit.weeks =>
          DateTime(t.year, t.month, t.day + 7 * _step * n, t.hour, t.minute),
        RecurrenceUnit.months =>
          _clampedDate(t.year, t.month + _step * n, t.day, t.hour, t.minute),
        RecurrenceUnit.years =>
          _clampedDate(t.year + _step * n, t.month, t.day, t.hour, t.minute),
      };

  /// Computes the next date based on the base date (used by afterDone series:
  /// the next occurrence counts from the moment the previous one was done).
  DateTime nextDate(DateTime base) => _nth(base, 1);

  /// A step index n with `_nth(t, n)` at or slightly before [from] – a cheap
  /// estimate so long-running series don't iterate from their first date.
  int _estimateIndex(DateTime t, DateTime from) {
    if (!from.isAfter(t)) return 0;
    final int units = switch (unit) {
      RecurrenceUnit.hours => from.difference(t).inHours ~/ _step,
      RecurrenceUnit.days => _calendarDays(t, from) ~/ _step,
      RecurrenceUnit.weeks => _calendarDays(t, from) ~/ (7 * _step),
      RecurrenceUnit.months =>
        ((from.year - t.year) * 12 + from.month - t.month) ~/ _step,
      RecurrenceUnit.years => (from.year - t.year) ~/ _step,
    };
    return units > 0 ? units - 1 : 0;
  }

  static int _calendarDays(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day))
          .inDays;

  /// Generates virtual occurrence dates in the range [from, to].
  /// Skips occurrences listed in [exceptions] (see [occurrenceKey]).
  List<DateTime> generateOccurrencesForRange({
    required DateTime templateDateTime,
    required DateTime from,
    required DateTime to,
    List<String> exceptions = const [],
  }) {
    final result = <DateTime>[];
    var n = _estimateIndex(templateDateTime, from);
    var current = _nth(templateDateTime, n);
    while (current.isBefore(from)) {
      current = _nth(templateDateTime, ++n);
    }

    while (!current.isAfter(to) && !isAfterEnd(current)) {
      if (!keyListContains(exceptions, current)) result.add(current);
      current = _nth(templateDateTime, ++n);
    }
    return result;
  }

  /// Human-readable description of the recurrence rule, e.g. "Daily • until 19.04.2027".
  String describe(AppLocalizations l10n) {
    final every = switch (unit) {
      RecurrenceUnit.hours => l10n.recurrenceEveryHours(interval),
      RecurrenceUnit.days => l10n.recurrenceEveryDays(interval),
      RecurrenceUnit.weeks => l10n.recurrenceEveryWeeks(interval),
      RecurrenceUnit.months => l10n.recurrenceEveryMonths(interval),
      RecurrenceUnit.years => l10n.recurrenceEveryYears(interval),
    };
    var result = type == RecurrenceType.afterDone
        ? '${l10n.recurrenceAfterDone}: $every'
        : every;

    if (endDate != null) {
      final d = endDate!;
      final dateStr =
          '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
      result = '$result  •  ${l10n.recurrenceUntilDate(dateStr)}';
    }

    return result;
  }

  /// The nearest series occurrence >= [from], skipping exceptions.
  /// Returns null when the series ended before [from].
  DateTime? nextOccurrenceFrom({
    required DateTime templateDateTime,
    required DateTime from,
    List<String> exceptions = const [],
  }) {
    final periodDays = switch (unit) {
      RecurrenceUnit.hours => (_step / 24).ceil() + 1,
      RecurrenceUnit.days => _step + 1,
      RecurrenceUnit.weeks => _step * 7 + 7,
      RecurrenceUnit.months => _step * 32 + 32,
      RecurrenceUnit.years => _step * 366 + 366,
    };
    // The search window starts at the later of [from] and the series start –
    // a series beginning weeks from now used to fall outside it (null). No
    // cap at endDate: a picker end date (midnight) includes that whole day,
    // and generateOccurrencesForRange already stops at [isAfterEnd].
    final windowStart =
        templateDateTime.isAfter(from) ? templateDateTime : from;
    final to = windowStart.add(Duration(days: periodDays * 10));
    final dates = generateOccurrencesForRange(
      templateDateTime: templateDateTime,
      from: from,
      to: to,
      exceptions: exceptions,
    );
    return dates.isNotEmpty ? dates.first : null;
  }

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'interval': interval,
        'unit': unit.name,
        'endDate':
            endDate != null ? Timestamp.fromDate(endDate!) : null,
      };

  factory RecurrenceConfig.fromMap(Map<String, dynamic> m) => RecurrenceConfig(
        type: RecurrenceType.values.firstWhere((e) => e.name == m['type'],
            orElse: () => RecurrenceType.fixed),
        interval: m['interval'] as int,
        unit: RecurrenceUnit.fromString(m['unit'] as String),
        endDate: m['endDate'] != null
            ? (m['endDate'] as Timestamp).toDate()
            : null,
      );

  @override
  List<Object?> get props => [type, interval, unit, endDate];
}

/// Ready-made presets shown as chips in the form.
class RecurrencePreset {
  const RecurrencePreset({required this.config});

  final RecurrenceConfig config;

  /// Chip label, e.g. "8 hrs (3×/day)" or "2 weeks" – from the ARB files.
  String label(AppLocalizations l10n) {
    final n = config.interval;
    return switch (config.unit) {
      RecurrenceUnit.hours => l10n.recurrencePresetHours(n, 24 ~/ n),
      RecurrenceUnit.days => l10n.recurrencePresetDays(n),
      RecurrenceUnit.weeks => l10n.recurrencePresetWeeks(n),
      RecurrenceUnit.months => l10n.recurrencePresetMonths(n),
      RecurrenceUnit.years => l10n.recurrencePresetYears(n),
    };
  }

  static const List<RecurrencePreset> all = [
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 8,
          unit: RecurrenceUnit.hours),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 12,
          unit: RecurrenceUnit.hours),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.days),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.weeks),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 2,
          unit: RecurrenceUnit.weeks),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 3,
          unit: RecurrenceUnit.months),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 6,
          unit: RecurrenceUnit.months),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.years),
    ),
    RecurrencePreset(
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 3,
          unit: RecurrenceUnit.years),
    ),
  ];
}
