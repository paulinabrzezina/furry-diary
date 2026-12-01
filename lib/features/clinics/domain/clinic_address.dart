// Polish postal address of a vet clinic: "ul. Zwycięstwa 10, 44-100 Gliwice".

/// A street that already starts with its type – an abbreviation ("ul.",
/// "al", "pl.", "os.", "bulw.") or a whole word ("Aleja", "Rynek", "Park"…)
/// followed by a space, never just the start of a name: "Parkowa 5" and
/// "Traktorowa 1" are streets that still need "ul.".
final _streetType = RegExp(
  r'^((ul|al|pl|os|bulw)(\.|\s)'
  r'|(aleja|aleje|plac|osiedle|rondo|skwer|bulwar|rynek|park|wybrzeże'
  r'|droga|trakt)(\s|$))',
  caseSensitive: false,
);

/// The street with its type: "Zwycięstwa 10" → "ul. Zwycięstwa 10";
/// "al. Wojska Polskiego 5" or "Rynek 3" stay as typed. Empty stays empty.
String formatStreet(String street) {
  final s = street.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return s;
  if (_streetType.hasMatch(s)) {
    // "ul Zwycięstwa" → "ul. Zwycięstwa"; "ul.Zwycięstwa" → "ul. Zwycięstwa"
    return s.replaceFirstMapped(
        RegExp(r'^(ul|al|pl|os|bulw)(\.\s?|\s)', caseSensitive: false),
        (m) => '${m[1]!.toLowerCase()}. ');
  }
  return 'ul. $s';
}

/// "44100" or "44-100" → "44-100"; anything else unchanged.
String formatPostalCode(String code) {
  final c = code.trim();
  final digits = RegExp(r'^(\d{2})-?(\d{3})$').firstMatch(c);
  return digits == null ? c : '${digits[1]}-${digits[2]}';
}

/// Empty, or a Polish postal code (00-000, the dash may be left out).
bool isValidPostalCode(String code) =>
    code.trim().isEmpty || RegExp(r'^\d{2}-?\d{3}$').hasMatch(code.trim());

/// "ul. Zwycięstwa 10, 44-100 Gliwice" – the parts that are filled in.
String formatClinicAddress({
  String? street,
  String? postalCode,
  String? city,
}) {
  final s = formatStreet(street ?? '');
  final place = [formatPostalCode(postalCode ?? ''), (city ?? '').trim()]
      .where((p) => p.isNotEmpty)
      .join(' ');
  return [s, place].where((p) => p.isNotEmpty).join(', ');
}

/// Empty, or a phone number: digits with optional spaces, dashes,
/// parentheses and a leading +, at least 9 digits.
bool isValidPhone(String phone) {
  final p = phone.trim();
  if (p.isEmpty) return true;
  if (!RegExp(r'^\+?[\d\s\-()]+$').hasMatch(p)) return false;
  return p.replaceAll(RegExp(r'\D'), '').length >= 9;
}

/// A Polish number in the usual groups: "600100200" → "600 100 200",
/// "+48600100200" → "+48 600 100 200"; anything else as typed (trimmed).
String formatPhone(String phone) {
  final p = phone.trim();
  final digits = p.replaceAll(RegExp(r'\D'), '');
  String groups(String nine) =>
      '${nine.substring(0, 3)} ${nine.substring(3, 6)} ${nine.substring(6)}';
  if (digits.length == 9 && !p.startsWith('+')) return groups(digits);
  if (digits.length == 11 &&
      digits.startsWith('48') &&
      (p.startsWith('+') || p.startsWith('48'))) {
    return '+48 ${groups(digits.substring(2))}';
  }
  return p;
}

/// `tel:` link for [phone] – digits and a leading + only.
Uri phoneUri(String phone) {
  final p = phone.trim();
  return Uri(
      scheme: 'tel',
      path:
          '${p.startsWith('+') ? '+' : ''}${p.replaceAll(RegExp(r'\D'), '')}');
}
