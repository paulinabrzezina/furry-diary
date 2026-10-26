import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/utils/date_utils.dart';

void main() {
  group('age', () {
    final born = DateTime(2023, 10, 25);

    test('the day before the birthday is not a full year/month yet', () {
      final now = DateTime(2026, 10, 24);
      expect(AppDateUtils.ageInYears(born, now: now), 2);
      expect(AppDateUtils.ageInMonths(born, now: now), 35); // 2 y 11 m
    });

    test('on the birthday the year and month are complete', () {
      final now = DateTime(2026, 10, 25);
      expect(AppDateUtils.ageInYears(born, now: now), 3);
      expect(AppDateUtils.ageInMonths(born, now: now), 36);
    });

    test('a young pet: months only', () {
      expect(AppDateUtils.ageInMonths(DateTime(2026, 8, 31),
          now: DateTime(2026, 10, 30)), 1);
    });

    test('birthday on the 31st counts on the last day of shorter months', () {
      final born = DateTime(2026, 1, 31);
      expect(AppDateUtils.ageInMonths(born, now: DateTime(2026, 2, 28)), 1);
      expect(AppDateUtils.ageInMonths(born, now: DateTime(2026, 4, 30)), 3);
      expect(AppDateUtils.ageInMonths(born, now: DateTime(2026, 4, 29)), 2);
    });

    test('born on 29 Feb: a full year on 28 Feb', () {
      expect(AppDateUtils.ageInYears(DateTime(2024, 2, 29),
          now: DateTime(2025, 2, 28)), 1);
    });
  });
}
