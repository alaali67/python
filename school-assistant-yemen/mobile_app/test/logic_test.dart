import 'package:flutter_test/flutter_test.dart';
import 'package:school_assistant/core/logic.dart';
import 'package:school_assistant/core/strings.dart';

void main() {
  group('mark validation', () {
    test('blank mark is missing, never zero', () {
      final v = validateMark('  ', 20);
      expect(v.ok, isTrue);
      expect(v.value, isNull);
    });
    test('zero is a real mark', () {
      final v = validateMark('0', 20);
      expect(v.ok, isTrue);
      expect(v.value, 0);
    });
    test('rejects marks above maximum, negative or non-numeric', () {
      expect(validateMark('21', 20).ok, isFalse);
      expect(validateMark('-1', 20).ok, isFalse);
      expect(validateMark('abc', 20).ok, isFalse);
    });
    test('accepts Arabic-Indic digits and decimal separators', () {
      expect(validateMark('١٥', 20).value, 15);
      expect(validateMark('12٫5', 20).value, 12.5);
      expect(validateMark('7,5', 20).value, 7.5);
    });
  });

  test('exponential backoff is capped at one hour', () {
    expect(backoffFor(0), const Duration(seconds: 30));
    expect(backoffFor(1), const Duration(seconds: 60));
    expect(backoffFor(20), const Duration(hours: 1));
  });

  test('offline authorization window', () {
    final now = DateTime(2026, 12, 1);
    expect(offlineAllowed(null, 21, now), isFalse);
    expect(offlineAllowed(now.subtract(const Duration(days: 3)), 21, now), isTrue);
    expect(offlineAllowed(now.subtract(const Duration(days: 30)), 21, now), isFalse);
  });

  test('attendance counting', () {
    expect(countStatuses(['present', 'absent', 'present']), {'present': 2, 'absent': 1});
  });

  test('every interface string exists in Arabic and English', () {
    expect(arabicKeys().difference(englishKeys()), isEmpty);
    expect(englishKeys().difference(arabicKeys()), isEmpty);
  });

  test('iso date formatting', () {
    expect(isoDate(DateTime(2026, 3, 7)), '2026-03-07');
  });
}
