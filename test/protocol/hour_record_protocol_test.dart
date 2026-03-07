import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// Protocol contract test: validates that the Dart parser agrees with the
/// shared test vectors in hour_record_vectors.json.
///
/// The C firmware tests (test_native.c) validate the same vectors from the
/// struct→bytes direction. If either side drifts, CI catches it.
void main() {
  late List<dynamic> vectors;

  setUpAll(() {
    final file = File('test/protocol/hour_record_vectors.json');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    vectors = json['vectors'] as List<dynamic>;
    expect(vectors, isNotEmpty, reason: 'Test vectors file is empty');
  });

  group('HourRecord v0 protocol contract', () {
    test('record size matches', () {
      expect(HourRecordParser.recordSizeV0, 7);
    });

    test('all vectors parse correctly (bytes → fields)', () {
      for (final v in vectors) {
        final vector = v as Map<String, dynamic>;
        final name = vector['name'] as String;
        final fields = vector['fields'] as Map<String, dynamic>;
        final hex = vector['bytes_hex'] as String;

        final bytes = _hexToBytes(hex);
        expect(bytes.length, 7, reason: '$name: expected 7 bytes');

        final parsed = HourRecordParser.parseV0(bytes);
        expect(parsed, isNotNull, reason: '$name: failed to parse');

        expect(parsed!.year, fields['year'], reason: '$name: year');
        expect(parsed.month, fields['month'], reason: '$name: month');
        expect(parsed.day, fields['day'], reason: '$name: day');
        expect(parsed.hour, fields['hour'], reason: '$name: hour');
        expect(parsed.sleepPct, fields['sleep_pct'], reason: '$name: sleep');
        expect(parsed.walkPct, fields['walk_pct'], reason: '$name: walk');
        expect(parsed.runPct, fields['run_pct'], reason: '$name: run');
        expect(parsed.turns, fields['turns'], reason: '$name: turns');
      }
    });

    test('end marker detected', () {
      final endBytes = _hexToBytes('00000000000000');
      final parsed = HourRecordParser.parseV0(endBytes);
      expect(parsed, isNotNull);
      expect(parsed!.isEndMarker, isTrue);
    });

    test('non-zero record is not end marker', () {
      final hex =
          (vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parseV0(_hexToBytes(hex));
      expect(parsed!.isEndMarker, isFalse);
    });

    test('wrong length returns null', () {
      expect(HourRecordParser.parseV0([1, 2, 3]), isNull);
      expect(HourRecordParser.parseV0([1, 2, 3, 4, 5, 6, 7, 8]), isNull);
    });

    test('parse() auto-detects v0 by length', () {
      final hex =
          (vectors.first as Map<String, dynamic>)['bytes_hex'] as String;
      final parsed = HourRecordParser.parse(_hexToBytes(hex));
      expect(parsed, isNotNull);
    });
  });
}

List<int> _hexToBytes(String hex) {
  final result = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    result.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return result;
}
