/// Sanitizes free-text input before it is written to Firestore.
///
/// Strips C0 control characters (U+0000–U+001F) except horizontal tab (\t)
/// and line feed (\n), which are valid in multiline fields. Also strips DEL
/// (U+007F). Trims surrounding whitespace. Returns null for blank strings so
/// callers can treat empty and absent values consistently.
class InputSanitizer {
  static final _controlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');

  static String? sanitize(String? input, {int? maxLength}) {
    if (input == null) return null;
    final s = input.trim().replaceAll(_controlChars, '');
    if (s.isEmpty) return null;
    return (maxLength != null && s.length > maxLength)
        ? s.substring(0, maxLength)
        : s;
  }

  static String sanitizeRequired(String input, {int? maxLength}) =>
      sanitize(input, maxLength: maxLength) ?? '';
}
