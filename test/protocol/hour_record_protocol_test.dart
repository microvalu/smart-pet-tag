import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// Protocol contract test: validates that the Dart parser agrees with the
/// shared `hour_record_vectors.json` fixtures, which encode the `HourRecord`
/// v4 (MLP) C struct layout from `hardware/firmware/types.h`.
///
/// If the Dart parser drifts from the firmware struct layout, CI catches it.
void main() {
  late List<dynamic> v4Vectors;

  setUpAll(() {
    final file = File('test/protocol/hour_record_vectors.json');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    v4Vectors =
        (json['v4'] as Map<String, dynamic>)['vectors'] as List<dynamic>;
    expect(v4Vectors, isNotEmpty, reason: 'v4 vectors file is empty');
  });

  group('HourRecord v4 protocol contract', () {
    test('record size matches', () {
      expect(HourRecordParser.recordSize, 15);
      expect(HourRecordParser.recordSizeV4, 15);
    });

    test('all vectors parse correctly (bytes → fields)', () {
      for (final v in v4Vectors) {
        final vector = v as Map<String, dynamic>;
        final name = vector['name'] as String;
        final fields = vector['fields'] as Map<String, dynamic>;
        final hex = vector['bytes_hex'] as String;

        final bytes = _hexToBytes(hex);
        expect(bytes.length, 15, reason: '$name: expected 15 bytes');

        if (name == 'end_marker') {
          expect(
            HourRecordParser.isEndMarkerBytes(bytes),
            isTrue,
            reason: '$name: should be detected as end marker',
          );
          // parseV4 still accepts it (version 0 is allowed for the marker case)
          // but consumers should use isEndMarker.
          continue;
        }

        final parsed = HourRecordParser.parseV4(bytes);
        expect(parsed, isNotNull, reason: '$name: failed to parse');

        expect(parsed!.version, fields['version'], reason: '$name: version');
        expect(parsed.year, fields['year'], reason: '$name: year');
        expect(parsed.month, fields['month'], reason: '$name: month');
        expect(parsed.day, fields['day'], reason: '$name: day');
        expect(parsed.hour, fields['hour'], reason: '$name: hour');
        expect(parsed.activeSec, fields['active_sec'], reason: '$name: active');
        expect(parsed.restSec, fields['rest_sec'], reason: '$name: rest');
        expect(parsed.totalSec, fields['total_sec'], reason: '$name: total');
        expect(
          parsed.activityIndex,
          fields['activity_index'],
          reason: '$name: activity_index',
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
      final endBytes = List<int>.filled(15, 0);
      expect(HourRecordParser.isEndMarkerBytes(endBytes), isTrue);
    });

    test('non-zero record is not end marker', () {
      final hex =
          (v4Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      expect(HourRecordParser.isEndMarkerBytes(_hexToBytes(hex)), isFalse);
    });

    test('battery millivolt decoding', () {
      final hex =
          (v4Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parseV4(_hexToBytes(hex));
      expect(parsed!.batteryEncoded, 100);
      // 2000 + 100 * 10 = 3000 mV
      expect(parsed.batteryMv, 3000);
    });

    test('battery sentinel 0xFF decodes to null mV (#45 artifact)', () {
      // Wire-format sentinel: when the firmware reads VDDH below REG0's
      // hold-up the sample is a SAADC artifact, not a depleted cell, so
      // it writes 0xFF and the app surfaces "unknown" instead of
      // pretending the cell is at 4540 mV (what the regular formula
      // would produce). Must agree with BATTERY_ENCODED_UNKNOWN in
      // hardware/firmware/config.h.
      final bytes = List<int>.filled(15, 0);
      bytes[0] = 4; // version
      bytes[14] = HourRecordParser.batteryUnknownEncoded;
      final parsed = HourRecordParser.parseV4(bytes);
      expect(parsed, isNotNull);
      expect(parsed!.batteryEncoded, 0xFF);
      expect(parsed.batteryMv, isNull);
    });

    test('battery encoded 254 still decodes via regular formula', () {
      // 254 is the highest non-sentinel value. Firmware clamps real
      // readings to 254 to keep 255 reserved for the sentinel.
      final bytes = List<int>.filled(15, 0);
      bytes[0] = 4;
      bytes[14] = 254;
      final parsed = HourRecordParser.parseV4(bytes);
      expect(parsed!.batteryEncoded, 254);
      expect(parsed.batteryMv, 2000 + 254 * 10);
    });

    test('negative temperature', () {
      final hex =
          (v4Vectors.firstWhere((v) => v['name'] == 'cold_resting')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parseV4(_hexToBytes(hex));
      expect(parsed!.temperature, -5);
    });

    test('wrong length returns null', () {
      expect(HourRecordParser.parseV4([1, 2, 3, 4, 5, 6, 7]), isNull);
      expect(HourRecordParser.parseV4(List<int>.filled(14, 0)), isNull);
      expect(HourRecordParser.parseV4(List<int>.filled(18, 0)), isNull);
    });

    test('rejects unknown version', () {
      final bytes = List<int>.filled(15, 0);
      bytes[0] = 1; // legacy v1, not accepted
      expect(HourRecordParser.parseV4(bytes), isNull);

      bytes[0] = 3; // legacy v3, not accepted
      expect(HourRecordParser.parseV4(bytes), isNull);
    });
  });

  group('parse() top-level', () {
    test('detects v4 by length', () {
      final hex =
          (v4Vectors.firstWhere((v) => v['name'] == 'typical_hour')
                  as Map<String, dynamic>)['bytes_hex']
              as String;
      final parsed = HourRecordParser.parse(_hexToBytes(hex));
      expect(parsed, isNotNull);
      expect(parsed!.version, 4);
    });

    test('rejects legacy 7B / 14B / 18B records', () {
      expect(HourRecordParser.parse(List<int>.filled(7, 0)), isNull);
      expect(HourRecordParser.parse(List<int>.filled(14, 0)), isNull);
      expect(HourRecordParser.parse(List<int>.filled(18, 0)), isNull);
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
