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
    this.maxOccurrences,
  });

  final RecurrenceType type;
  final int interval;
  final RecurrenceUnit unit;

  /// Maks. liczba powtórzeń (tylko dla [RecurrenceType.fixed]). null = bez limitu.
  final int? maxOccurrences;

  /// Oblicza następną datę na podstawie bazy (data zdarzenia lub chwila obecna).
  DateTime nextDate(DateTime base) {
    return switch (unit) {
      RecurrenceUnit.hours =>
        base.add(Duration(hours: interval)),
      RecurrenceUnit.days =>
        base.add(Duration(days: interval)),
      RecurrenceUnit.weeks =>
        base.add(Duration(days: interval * 7)),
      RecurrenceUnit.months =>
        DateTime(base.year, base.month + interval, base.day,
            base.hour, base.minute),
      RecurrenceUnit.years =>
        DateTime(base.year + interval, base.month, base.day,
            base.hour, base.minute),
    };
  }

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'interval': interval,
        'unit': unit.name,
        'maxOccurrences': maxOccurrences,
      };

  factory RecurrenceConfig.fromMap(Map<String, dynamic> m) => RecurrenceConfig(
        type: RecurrenceType.values.firstWhere((e) => e.name == m['type'],
            orElse: () => RecurrenceType.fixed),
        interval: m['interval'] as int,
        unit: RecurrenceUnit.fromString(m['unit'] as String),
        maxOccurrences: m['maxOccurrences'] as int?,
      );

  @override
  List<Object?> get props => [type, interval, unit, maxOccurrences];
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
