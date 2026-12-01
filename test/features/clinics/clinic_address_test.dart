import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/clinics/domain/clinic_address.dart';

// A vet clinic's address in the Polish form ("ul. Zwycięstwa 10,
// 44-100 Gliwice") and its phone.
void main() {
  group('street', () {
    test('gets "ul." when it has no street type', () {
      expect(formatStreet('Zwycięstwa 10'), 'ul. Zwycięstwa 10');
      expect(formatStreet('  Zwycięstwa   10 '), 'ul. Zwycięstwa 10');
    });

    test('keeps the type that was typed', () {
      expect(formatStreet('ul. Zwycięstwa 10'), 'ul. Zwycięstwa 10');
      expect(formatStreet('al. Wojska Polskiego 5'), 'al. Wojska Polskiego 5');
      expect(formatStreet('pl. Krakowski 1'), 'pl. Krakowski 1');
      expect(formatStreet('os. Sikornik 3'), 'os. Sikornik 3');
      expect(formatStreet('Rynek 3'), 'Rynek 3');
      expect(formatStreet('Aleja Przyjaźni 4'), 'Aleja Przyjaźni 4');
    });

    test('a name that only starts like a street type still gets "ul."', () {
      expect(formatStreet('Parkowa 5'), 'ul. Parkowa 5');
      expect(formatStreet('Traktorowa 1'), 'ul. Traktorowa 1');
      expect(formatStreet('Placowa 2'), 'ul. Placowa 2');
      expect(formatStreet('Skwerowa 3'), 'ul. Skwerowa 3');
      expect(formatStreet('Ulanska 4'), 'ul. Ulanska 4');
      expect(formatStreet('Park Śląski 1'), 'Park Śląski 1');
    });

    test('adds the missing dot', () {
      expect(formatStreet('ul Zwycięstwa 10'), 'ul. Zwycięstwa 10');
      expect(formatStreet('Al Korfantego 2'), 'al. Korfantego 2');
      expect(formatStreet('ul.Zwycięstwa 10'), 'ul. Zwycięstwa 10');
    });

    test('empty stays empty', () => expect(formatStreet('  '), ''));
  });

  group('postal code', () {
    test('valid: 00-000, the dash may be left out, or empty', () {
      expect(isValidPostalCode('44-100'), isTrue);
      expect(isValidPostalCode('44100'), isTrue);
      expect(isValidPostalCode(''), isTrue);
      expect(isValidPostalCode('4410'), isFalse);
      expect(isValidPostalCode('44-1000'), isFalse);
      expect(isValidPostalCode('ab-cde'), isFalse);
    });

    test('formatted with the dash', () {
      expect(formatPostalCode('44100'), '44-100');
      expect(formatPostalCode(' 44-100 '), '44-100');
    });
  });

  group('full address', () {
    test('street, postal code and city', () {
      expect(
        formatClinicAddress(
            street: 'Zwycięstwa 10', postalCode: '44100', city: 'Gliwice'),
        'ul. Zwycięstwa 10, 44-100 Gliwice',
      );
    });

    test('only the parts filled in', () {
      expect(formatClinicAddress(street: 'Zwycięstwa 10'), 'ul. Zwycięstwa 10');
      expect(formatClinicAddress(postalCode: '44-100', city: 'Gliwice'),
          '44-100 Gliwice');
      expect(formatClinicAddress(), '');
    });
  });

  group('phone', () {
    test('valid: at least 9 digits, usual separators', () {
      expect(isValidPhone('600100200'), isTrue);
      expect(isValidPhone('+48 600-100-200'), isTrue);
      expect(isValidPhone('(32) 123 45 67'), isTrue);
      expect(isValidPhone(''), isTrue);
      expect(isValidPhone('12345'), isFalse);
      expect(isValidPhone('600 abc 200'), isFalse);
    });

    test('Polish numbers in groups of three', () {
      expect(formatPhone('600100200'), '600 100 200');
      expect(formatPhone('600-100-200'), '600 100 200');
      expect(formatPhone('+48600100200'), '+48 600 100 200');
      expect(formatPhone('+44 20 7946 0958'), '+44 20 7946 0958');
    });

    test('tel: link keeps only digits and the leading +', () {
      expect(phoneUri('+48 600 100 200').toString(), 'tel:+48600100200');
      expect(phoneUri('(32) 123 45 67').toString(), 'tel:321234567');
    });
  });
}
