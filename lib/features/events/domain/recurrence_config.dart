import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

enum RecurrenceType {
  fixed,     // kolejne od pierwotnej daty wydarzenia
  afterDone, // kolejne od momentu oznaczenia jako wykonane
}

enum RecurrenceUnit {
  hours,
  days,
  weeks,
  months,
  years;

  String labelPl(int n) => switch (this) {
        RecurrenceUnit.hours => 'godz.',
        RecurrenceUnit.days => 'dni',
        RecurrenceUnit.weeks => 'tydz.',
        RecurrenceUnit.months => 'mies.',
        RecurrenceUnit.years => 'lat(a)',
      };

  String labelEn(int n) => switch (this) {
        RecurrenceUnit.hours => n == 1 ? 'hour' : 'hours',
        RecurrenceUnit.days => n == 1 ? 'day' : 'days',
        RecurrenceUnit.weeks => n == 1 ? 'week' : 'weeks',
        RecurrenceUnit.months => n == 1 ? 'month' : 'months',
        RecurrenceUnit.years => n == 1 ? 'year' : 'years',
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
  final RecurrenceUnit unit;

  /// Opcjonalna data końcowa serii (null = bez końca).
  final DateTime? endDate;

  /// Klucz daty w formacie YYYY-MM-DD — używany do wyjątków i ukończeń.
  static String isoDateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Oblicza następną datę na podstawie bazy.
  DateTime nextDate(DateTime base) => switch (unit) {
        RecurrenceUnit.hours => base.add(Duration(hours: interval)),
        RecurrenceUnit.days => base.add(Duration(days: interval)),
        RecurrenceUnit.weeks => base.add(Duration(days: interval * 7)),
        RecurrenceUnit.months => DateTime(
            base.year, base.month + interval, base.day, base.hour, base.minute),
        RecurrenceUnit.years => DateTime(
            base.year + interval, base.month, base.day, base.hour, base.minute),
      };

  /// Generuje wirtualne daty wystąpień w przedziale [from, to].
  /// Pomija daty z listy [exceptions] (format YYYY-MM-DD).
  List<DateTime> generateOccurrencesForRange({
    required DateTime templateDateTime,
    required DateTime from,
    required DateTime to,
    List<String> exceptions = const [],
  }) {
    final result = <DateTime>[];
    var current = templateDateTime;

    // Optymalizacja: dla stałych jednostek czasu matematycznie wyznaczamy
    // pierwszy krok >= from bez iterowania od początku serii.
    // Months/years mają nieregularne długości — muszą iterować.
    if (current.isBefore(from)) {
      if (unit == RecurrenceUnit.hours ||
          unit == RecurrenceUnit.days ||
          unit == RecurrenceUnit.weeks) {
        final stepSeconds = switch (unit) {
          RecurrenceUnit.hours => interval * 3600,
          RecurrenceUnit.days => interval * 86400,
          RecurrenceUnit.weeks => interval * 7 * 86400,
          _ => throw StateError('unreachable'),
        };
        final diff = from.difference(current).inSeconds;
        final steps = diff ~/ stepSeconds;
        current = current.add(Duration(seconds: steps * stepSeconds));
        // Korekta: możemy być o jeden krok za wcześnie (rounding down)
        if (current.isBefore(from)) {
          current = current.add(Duration(seconds: stepSeconds));
        }
      } else {
        // months / years: iteruj krok po kroku
        while (current.isBefore(from)) {
          current = nextDate(current);
          if (endDate != null && current.isAfter(endDate!)) return result;
        }
      }
    }

    // Zbierz wystąpienia w zakresie
    while (!current.isAfter(to)) {
      if (endDate != null && current.isAfter(endDate!)) break;
      if (!exceptions.contains(isoDateKey(current))) {
        result.add(current);
      }
      current = nextDate(current);
    }

    return result;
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

/// Gotowe presety widoczne jako chipy w formularzu.
class RecurrencePreset {
  const RecurrencePreset({
    required this.labelPl,
    required this.labelEn,
    required this.config,
  });

  final String labelPl;
  final String labelEn;
  final RecurrenceConfig config;

  static const List<RecurrencePreset> all = [
    RecurrencePreset(
      labelPl: '8 godz.\n(3×/dzień)',
      labelEn: '8 hrs\n(3×/day)',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 8,
          unit: RecurrenceUnit.hours),
    ),
    RecurrencePreset(
      labelPl: '12 godz.\n(2×/dzień)',
      labelEn: '12 hrs\n(2×/day)',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 12,
          unit: RecurrenceUnit.hours),
    ),
    RecurrencePreset(
      labelPl: '1 dzień',
      labelEn: '1 day',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.days),
    ),
    RecurrencePreset(
      labelPl: '1 tydzień',
      labelEn: '1 week',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.weeks),
    ),
    RecurrencePreset(
      labelPl: '2 tygodnie',
      labelEn: '2 weeks',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 2,
          unit: RecurrenceUnit.weeks),
    ),
    RecurrencePreset(
      labelPl: '1 miesiąc',
      labelEn: '1 month',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months),
    ),
    RecurrencePreset(
      labelPl: '3 miesiące',
      labelEn: '3 months',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 3,
          unit: RecurrenceUnit.months),
    ),
    RecurrencePreset(
      labelPl: '6 miesięcy',
      labelEn: '6 months',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 6,
          unit: RecurrenceUnit.months),
    ),
    RecurrencePreset(
      labelPl: '1 rok',
      labelEn: '1 year',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.years),
    ),
    RecurrencePreset(
      labelPl: '3 lata',
      labelEn: '3 years',
      config: RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 3,
          unit: RecurrenceUnit.years),
    ),
  ];
}
