import 'package:intl/intl.dart';

abstract final class AppDateUtils {
  /// Format daty zależny od języka:
  /// PL → d/MM.yyyy (np. 5/04.2026)
  /// EN → MM/dd/yyyy (np. 04/05/2026)
  static String formatDate(DateTime date, {String locale = 'pl'}) {
    if (locale == 'pl') {
      return DateFormat("d.MM.yyyy").format(date);
    }
    return DateFormat.yMd('en').format(date);
  }

  static String formatDateTime(DateTime date, {String locale = 'pl'}) {
    if (locale == 'pl') {
      return '${formatDate(date, locale: locale)} ${formatTime(date)}';
    }
    return '${formatDate(date, locale: locale)} ${formatTime(date)}';
  }

  static String formatTime(DateTime date) {
    return DateFormat.Hm().format(date);
  }

  /// Zwraca "Dziś", "Jutro" lub sformatowaną datę.
  static String smartDate(DateTime date, {String locale = 'pl'}) {
    final today = DateTime.now();
    if (isSameDay(date, today)) {
      return locale == 'pl' ? 'Dziś' : 'Today';
    }
    if (isSameDay(date, today.add(const Duration(days: 1)))) {
      return locale == 'pl' ? 'Jutro' : 'Tomorrow';
    }
    return formatDate(date, locale: locale);
  }

  /// Zwraca pełne lata między datą urodzenia a dziś.
  static int ageInYears(DateTime birthDate) {
    final today = DateTime.now();
    int age = today.year - birthDate.year;
    if (today.month < birthDate.month ||
        (today.month == birthDate.month && today.day < birthDate.day)) {
      age--;
    }
    return age;
  }

  static int ageInMonths(DateTime birthDate) {
    final today = DateTime.now();
    return (today.year - birthDate.year) * 12 +
        today.month -
        birthDate.month;
  }

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Parsuje datę z query parametru URL z walidacją zakresu 2000–2100.
  /// Zwraca null dla nieprawidłowych lub poza-zakresowych dat.
  static DateTime? parseUrlDate(String? raw) {
    if (raw == null) return null;
    final dt = DateTime.tryParse(raw);
    if (dt == null) return null;
    if (dt.year < 2000 || dt.year > 2100) return null;
    return dt;
  }
}
