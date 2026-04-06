import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// Protocol contract test: validates that the Dart parser agrees with the
/// shared test vectors in hour_record_vectors.json.
///
/// The test vectors encode the C struct layout from types.h. If the Dart
/// parser drifts from the firmware struct layout, CI catches it.
void main() {
  late Map<String, dynamic> json;
  late List<dynamic> v0Vectors;
  late List<dynamic> v1Vectors;
  late List<dynamic> v3Vectors;

  setUpAll(() {
    final file = File('test/protocol/hour_record_vectors.json');
    json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    v0Vectors =
        (json['v0'] as Map<String, dynamic>)['vectors'] as List<dynamic>;
    v1Vectors =
        (json['v1'] as Map<String, dynamic>)['vectors'] as List<dynamic>;
    v3Vectors =
        (json['v3'] as Map<String, dynamic>)['vectors'] as List<dynamic>;
    expect(v0Vectors, isNotEmpty, reason: 'v0 vectors file is empty');
    expect(v1Vectors, isNotEmpty, reason: 'v1 vectors file is empty');
    expect(v3Vectors, isNotEmpty, reason: 'v3 vectors file is empty');
  });

  group('HourRecord v0 protocol contract', () {
    test('record size matches', () {
      expect(HourRecordParser.recordSizeV0, 7);
    });

    test('all vectors parse correctly (bytes → fields)', () {
      for (final v in v0Vectors) {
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
        expect(
          parsed.sleepSec,
          (fields['sleep_pct'] as int) * 36,
          reason: '$name: sleep_sec',
        );
        expect(
          parsed.walkSec,
          (fields['walk_pct'] as int) * 36,
          reason: '$name: walk_sec',
        );
        expect(
          parsed.runSec,
          (fields['run_pct'] as int) * 36,
          reason: '$name: run_sec',
        );
      }
    });

    test('end marker detected', () {
      final endBytes = _hexToBytes('00000000000000');
      final parsed = HourRecordParser.parseV0(endBytes);
      expect(parsed, isNotNull);
      expect(parsed!.isEndMarker, isTrue);
    });

    test('wrong length returns null', () {
      expect(HourRecordParser.parseV0([1, 2, 3]), isNull);
      expect(HourRecordParser.parseV0([1, 2, 3, 4, 5, 6, 7, 8]), isNull);
    });
  });

  group('HourRecord v1 protocol contract', () {
    test('record size matches', () {
      expect(HourRecordParser.recordSizeV1, 14);
    });

    test('all vectors parse correctly (bytes → fields)', () {
      for (final v in v1Vectors) {
        final vector = v as Map<String, dynamic>;
        final name = vector['name'] as String;
        final fields = vector['fields'] as Map<String, dynamic>;
        final hex = vector['bytes_hex'] as String;

        final bytes = _hexToBytes(hex);
        expect(bytes.length, 14, reason: '$name: expected 14 bytes');

        if (name == 'end_marker') {
          expect(
            HourRecordParser.isEndMarkerBytes(bytes),
            isTrue,
            reason: '$name: should be detected as end marker',
          );
          continue;
        }

        final parsed = HourRecordParser.parseV1(bytes);
        expect(parsed, isNotNull, reason: '$name: failed to parse');

        expect(parsed!.version, fields['version'], reason: '$name: version');
        expect(parsed.year, fields['year'], reason: '$name: year');
        expect(parsed.month, fields['month'], reason: '$name: month');
        expect(parsed.day, fields['day'], reason: '$name: day');
        expect(parsed.hour, fields['hour'], reason: '$name: hour');
        expect(
          parsed.sleepSec,
          (fields['sleep_pct'] as int) * 36,
          reason: '$name: sleep_sec',
        );
        expect(
          parsed.walkSec,
          (fields['walk_pct'] as int) * 36,
          reason: '$name: walk_sec',
        );
        expect(
          parsed.runSec,
          (fields['run_pct'] as int) * 36,
          reason: '$name: run_sec',
        );
        expect(parsed.steps, fields['steps'], reason: '$name: steps');
        expect(
          parsed.posChanges,
          fields['pos_changes'],
          reason: '$name: pos_changes',
        );
        expect(
          parsed.temperature,
          fields['temperature'],
          reason: '$name: temperature',
        );
        expect(
          parsed.batteryEncoded,
          fields['battery'],
          reason: '$name: battery',
        );
      }
    });

    test('end marker is all zeros', () {
      final endBytes = List<int>.filled(14, 0);
      expect(HourRecordParser.isEndMarkerBytes(endBytes), isTrue);
    });

    test('non-zero record is not end marker', () {
      final hex =
          (v1Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      expect(HourRecordParser.isEndMarkerBytes(_hexToBytes(hex)), isFalse);
    });

    test('battery millivolt decoding', () {
      final hex =
          (v1Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parseV1(_hexToBytes(hex));
      expect(parsed!.batteryEncoded, 100);
      expect(parsed.batteryMv, 3000);
    });

    test('negative temperature', () {
      final hex =
          (v1Vectors.firstWhere((v) => v['name'] == 'cold_resting')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parseV1(_hexToBytes(hex));
      expect(parsed!.temperature, -5);
    });

    test('wrong length returns null', () {
      expect(HourRecordParser.parseV1([1, 2, 3, 4, 5, 6, 7]), isNull);
      expect(HourRecordParser.parseV1(List.filled(15, 0)), isNull);
    });

    test('rejects version != 1', () {
      final bytes = List<int>.filled(14, 0);
      bytes[0] = 2;
      expect(HourRecordParser.parseV1(bytes), isNull);

      bytes[0] = 255;
      expect(HourRecordParser.parseV1(bytes), isNull);
    });

    test('v1 end marker parsed via parse() returns version 0', () {
      final endBytes = List<int>.filled(14, 0);
      final parsed = HourRecordParser.parse(endBytes);
      expect(
        parsed,
        isNull,
        reason: 'all-zero 14B has version=0, parseV1 rejects it',
      );
    });

    test('isEndMarker flag on non-zero v0 record is false', () {
      final hex =
          (v0Vectors.first as Map<String, dynamic>)['bytes_hex'] as String;
      final parsed = HourRecordParser.parseV0(_hexToBytes(hex));
      expect(parsed, isNotNull);
      if (parsed!.year != 0 || parsed.month != 0) {
        expect(parsed.isEndMarker, isFalse);
      }
    });
  });

  group('HourRecord v3 protocol contract', () {
    test('record size matches', () {
      expect(HourRecordParser.recordSizeV3, 18);
    });

    test('all vectors parse correctly (bytes → fields)', () {
      for (final v in v3Vectors) {
        final vector = v as Map<String, dynamic>;
        final name = vector['name'] as String;
        final fields = vector['fields'] as Map<String, dynamic>;
        final hex = vector['bytes_hex'] as String;

        final bytes = _hexToBytes(hex);
        expect(bytes.length, 18, reason: '$name: expected 18 bytes');

        if (name == 'end_marker') {
          expect(
            HourRecordParser.isEndMarkerBytes(bytes),
            isTrue,
            reason: '$name: should be detected as end marker',
          );
          continue;
        }

        final parsed = HourRecordParser.parseV3(bytes);
        expect(parsed, isNotNull, reason: '$name: failed to parse');

        expect(parsed!.version, fields['version'], reason: '$name: version');
        expect(parsed.year, fields['year'], reason: '$name: year');
        expect(parsed.month, fields['month'], reason: '$name: month');
        expect(parsed.day, fields['day'], reason: '$name: day');
        expect(parsed.hour, fields['hour'], reason: '$name: hour');
        expect(parsed.sleepSec, fields['sleep_sec'], reason: '$name: sleep');
        expect(parsed.walkSec, fields['walk_sec'], reason: '$name: walk');
        expect(parsed.runSec, fields['run_sec'], reason: '$name: run');
        expect(parsed.steps, fields['steps'], reason: '$name: steps');
        expect(parsed.totalSec, fields['total_sec'], reason: '$name: total');
        expect(
          parsed.temperature,
          fields['temperature'],
          reason: '$name: temperature',
        );
        expect(
          parsed.batteryEncoded,
          fields['battery'],
          reason: '$name: battery',
        );
      }
    });

    test('wrong length returns null', () {
      expect(HourRecordParser.parseV3([1, 2, 3, 4, 5, 6, 7]), isNull);
      expect(HourRecordParser.parseV3(List.filled(14, 0)), isNull);
    });

    test('rejects version != 3', () {
      final bytes = List<int>.filled(18, 0);
      bytes[0] = 1;
      expect(HourRecordParser.parseV3(bytes), isNull);
    });
  });

  group('parse() auto-detection', () {
    test('detects v0 by length', () {
      final hex =
          (v0Vectors.first as Map<String, dynamic>)['bytes_hex'] as String;
      final parsed = HourRecordParser.parse(_hexToBytes(hex));
      expect(parsed, isNotNull);
      expect(parsed!.version, 0);
    });

    test('detects v1 by length', () {
      final hex =
          (v1Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parse(_hexToBytes(hex));
      expect(parsed, isNotNull);
      expect(parsed!.version, 1);
    });

    test('detects v3 by length', () {
      final hex =
          (v3Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parse(_hexToBytes(hex));
      expect(parsed, isNotNull);
      expect(parsed!.version, 3);
    });

    test('unknown length returns null', () {
      expect(HourRecordParser.parse([1, 2, 3, 4, 5]), isNull);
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
