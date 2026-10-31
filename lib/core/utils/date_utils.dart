import 'package:intl/intl.dart';

abstract final class AppDateUtils {
  /// Locale-dependent date format:
  /// PL → d/MM.yyyy (e.g. 5/04.2026)
  /// EN → MM/dd/yyyy (e.g. 04/05/2026)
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

  /// Returns "Today", "Tomorrow", or the formatted date.
  static String smartDate(DateTime date, {String locale = 'pl'}) {
    final today = DateTime.now();
    if (isSameDay(date, today)) {
      return locale == 'pl' ? 'Dziś' : 'Today';
    }
    if (daysBetween(today, date) == 1) {
      return locale == 'pl' ? 'Jutro' : 'Tomorrow';
    }
    return formatDate(date, locale: locale);
  }

  /// Returns the number of full years between the birth date and today.
  static int ageInYears(DateTime birthDate, {DateTime? now}) =>
      ageInMonths(birthDate, now: now) ~/ 12;

  static int ageInMonths(DateTime birthDate, {DateTime? now}) {
    final today = now ?? DateTime.now();
    var months = (today.year - birthDate.year) * 12 +
        today.month -
        birthDate.month;
    // A month counts only once its day is reached (born 25.10, on 24.10 three
    // years later it's 35 months – it used to say "2 years 12 months"). A
    // birthday past the end of a shorter month counts on its last day
    // (born 31.01 → a full month on 28/29.02, 30.04…; born 29.02 → 28.02).
    final lastDayThisMonth = DateTime(today.year, today.month + 1, 0).day;
    final dueDay = birthDate.day > lastDayThisMonth
        ? lastDayThisMonth
        : birthDate.day;
    if (today.day < dueDay) months--;
    return months;
  }

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Midnight of the given day (drops the time of day).
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Calendar days from [from] to [to] (negative if [to] is earlier). Counted
  /// on UTC dates: local midnights around a DST change are 23 or 25 hours
  /// apart, so `.inDays` of their difference came out a day short.
  static int daysBetween(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  /// Parses a date from a URL query parameter, validating the 2000–2100 range.
  /// Returns null for invalid or out-of-range dates.
  static DateTime? parseUrlDate(String? raw) {
    if (raw == null) return null;
    final dt = DateTime.tryParse(raw);
    if (dt == null) return null;
    if (dt.year < 2000 || dt.year > 2100) return null;
    return dt;
  }
}
