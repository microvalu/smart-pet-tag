import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/utils/age_validator.dart';

void main() {
  group('AgeValidator', () {
    test('parse returns null for empty string', () {
      expect(AgeValidator.parse(''), isNull);
      expect(AgeValidator.parse('   '), isNull);
    });

    test('parse returns age for valid single digit', () {
      expect(AgeValidator.parse('0'), 0);
      expect(AgeValidator.parse('3'), 3);
      expect(AgeValidator.parse('9'), 9);
    });

    test('parse returns age for valid two digits', () {
      expect(AgeValidator.parse('10'), 10);
      expect(AgeValidator.parse('25'), 25);
    });

    test('parse returns null for out of range', () {
      expect(AgeValidator.parse('-1'), isNull);
      expect(AgeValidator.parse('26'), isNull);
      expect(AgeValidator.parse('100'), isNull);
    });

    test('parse returns null for non-numeric', () {
      expect(AgeValidator.parse('abc'), isNull);
      expect(AgeValidator.parse('3a'), isNull);
      expect(AgeValidator.parse('3.5'), isNull);
    });

    test('parse trims whitespace', () {
      expect(AgeValidator.parse('  5  '), 5);
    });

    test('isValid returns true for valid ages', () {
      expect(AgeValidator.isValid('0'), isTrue);
      expect(AgeValidator.isValid('3'), isTrue);
      expect(AgeValidator.isValid('25'), isTrue);
    });

    test('isValid returns false for invalid input', () {
      expect(AgeValidator.isValid(''), isFalse);
      expect(AgeValidator.isValid('26'), isFalse);
      expect(AgeValidator.isValid('abc'), isFalse);
    });
  });

  group('Age input formatters', () {
    final formatters = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(2),
    ];

    TextEditingValue applyFormatters(
      TextEditingValue oldValue,
      String newText,
    ) {
      var result = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newText.length),
      );
      for (final f in formatters) {
        result = f.formatEditUpdate(oldValue, result);
      }
      return result;
    }

    test('allows digits only', () {
      final result = applyFormatters(
        const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        ),
        '3',
      );
      expect(result.text, '3');
    });

    test('rejects non-digits', () {
      final result = applyFormatters(
        const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        ),
        'a',
      );
      expect(result.text, '');
    });

    test('limits to 2 characters', () {
      final result = applyFormatters(
        const TextEditingValue(
          text: '12',
          selection: TextSelection.collapsed(offset: 2),
        ),
        '123',
      );
      expect(result.text, '12');
    });

    test('allows 0-25 range values', () {
      expect(
        applyFormatters(
          const TextEditingValue(
            text: '',
            selection: TextSelection.collapsed(offset: 0),
          ),
          '0',
        ).text,
        '0',
      );
      expect(
        applyFormatters(
          const TextEditingValue(
            text: '2',
            selection: TextSelection.collapsed(offset: 1),
          ),
          '25',
        ).text,
        '25',
      );
    });
  });
}
