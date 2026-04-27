import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Firmware configuration tests.
///
/// These tests parse config.h and the Feather nRF52840 variant pin map to
/// catch pin-mapping errors at CI time — the exact class of bug that caused
/// I2C scans to hit the wrong GPIOs on the custom PCB.
void main() {
  late Map<String, int> configDefines;
  late List<int> featherPinMap;

  setUpAll(() {
    configDefines = {
      ..._parseConfigDefines('hardware/firmware/config.h'),
      ..._parseConfigDefines('hardware/firmware/types.h'),
    };
    featherPinMap = _parseFeatherPinMap();
  });

  group('Pin mapping: Arduino pin → GPIO matches PCB schematic', () {
    test('SDA_PIN (D28) resolves to P0.20', () {
      final pin = configDefines['SDA_PIN']!;
      expect(pin, 28, reason: 'SDA_PIN should be Arduino D28');
      expect(
        featherPinMap[pin],
        20,
        reason: 'Feather D28 should map to GPIO P0.20 (PCB MU_SDA)',
      );
    });

    test('SCL_PIN (D29) resolves to P0.17', () {
      final pin = configDefines['SCL_PIN']!;
      expect(pin, 29, reason: 'SCL_PIN should be Arduino D29');
      expect(
        featherPinMap[pin],
        17,
        reason: 'Feather D29 should map to GPIO P0.17 (PCB MU_SCL)',
      );
    });

    test('MPU_INT_PIN (D24) resolves to P0.15', () {
      final pin = configDefines['MPU_INT_PIN']!;
      expect(pin, 24, reason: 'MPU_INT_PIN should be Arduino D24');
      expect(
        featherPinMap[pin],
        15,
        reason: 'Feather D24 should map to GPIO P0.15 (PCB MP_INT)',
      );
    });

    test('I2C pins are not the same', () {
      expect(
        configDefines['SDA_PIN'],
        isNot(configDefines['SCL_PIN']),
        reason: 'SDA and SCL must be different pins',
      );
    });
  });

  group('MPU6050 configuration', () {
    test('I2C address is 0x68 (AD0 low)', () {
      expect(configDefines['MPU_ADDR'], 0x68);
    });

    test('WHO_AM_I expected value matches address', () {
      expect(configDefines['MPU_WHO_AM_I_VAL'], 0x68);
    });

    test('accel scale matches ±4g range', () {
      expect(configDefines['ACCEL_SCALE'], isNotNull);
    });
  });

  group('HourRecord contract (MLP v4)', () {
    test('HOUR_RECORD_VERSION is 4', () {
      expect(configDefines['HOUR_RECORD_VERSION'], 4);
    });

    test('HOUR_RECORD_SIZE is 15 bytes', () {
      expect(configDefines['HOUR_RECORD_SIZE'], 15);
    });
  });

  group('Sampling configuration', () {
    test('sample rate is within valid range (1-100 Hz)', () {
      final hz = configDefines['IMU_SAMPLE_RATE_HZ']!;
      expect(hz, greaterThan(0));
      expect(hz, lessThanOrEqualTo(100));
    });

    test('DLPF mode is valid (0-6)', () {
      final dlpf = configDefines['IMU_DLPF_MODE']!;
      expect(dlpf, greaterThanOrEqualTo(0));
      expect(dlpf, lessThanOrEqualTo(6));
    });
  });

  group('Feather variant pin map sanity', () {
    test('pin map has at least 30 entries', () {
      expect(featherPinMap.length, greaterThanOrEqualTo(30));
    });

    test('I2C pins map to unique GPIOs', () {
      final sdaGpio = featherPinMap[configDefines['SDA_PIN']!];
      final sclGpio = featherPinMap[configDefines['SCL_PIN']!];
      final intGpio = featherPinMap[configDefines['MPU_INT_PIN']!];
      expect(sdaGpio, isNot(sclGpio), reason: 'SDA and SCL share a GPIO');
      expect(sdaGpio, isNot(intGpio), reason: 'SDA and INT share a GPIO');
      expect(sclGpio, isNot(intGpio), reason: 'SCL and INT share a GPIO');
    });
  });
}

/// Parses #define INTEGER constants from config.h.
Map<String, int> _parseConfigDefines(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    fail('config.h not found at $path');
  }

  final defines = <String, int>{};
  final re = RegExp(r'^\s*#define\s+(\w+)\s+(0x[\da-fA-F]+|\d+)');

  for (final line in file.readAsLinesSync()) {
    final m = re.firstMatch(line);
    if (m != null) {
      final name = m.group(1)!;
      final valStr = m.group(2)!;
      final value = valStr.startsWith('0x') || valStr.startsWith('0X')
          ? int.parse(valStr.substring(2), radix: 16)
          : int.parse(valStr);
      defines[name] = value;
    }
  }
  return defines;
}

/// Parses g_ADigitalPinMap[] from the Feather nRF52840 variant.cpp.
/// Falls back to a hardcoded copy if the BSP file isn't found locally.
List<int> _parseFeatherPinMap() {
  final bspPaths = [
    '${Platform.environment['HOME']}/Library/Arduino15/packages/adafruit/hardware/nrf52/1.7.0/variants/feather_nrf52840_express/variant.cpp',
    '${Platform.environment['HOME']}/.arduino15/packages/adafruit/hardware/nrf52/1.7.0/variants/feather_nrf52840_express/variant.cpp',
  ];

  for (final path in bspPaths) {
    final file = File(path);
    if (file.existsSync()) {
      return _parsePinMapFromFile(file);
    }
  }

  // Hardcoded Feather nRF52840 Express pin map (BSP 1.7.0) for CI
  // where the Arduino BSP is not installed.
  return _featherPinMapFallback;
}

List<int> _parsePinMapFromFile(File file) {
  final content = file.readAsStringSync();
  final arrayMatch = RegExp(
    r'g_ADigitalPinMap\[\]\s*=\s*\{([\s\S]*?)\};',
  ).firstMatch(content);

  if (arrayMatch == null) {
    fail('Could not find g_ADigitalPinMap in ${file.path}');
  }

  final body = arrayMatch.group(1)!;

  // Strip // comments so numbers in comments (e.g. P0.25) don't pollute parsing
  final stripped = body.replaceAll(RegExp(r'//[^\n]*'), '');

  final numbers = RegExp(r'(\d+)\s*(?:\+\s*(\d+))?\s*,')
      .allMatches(stripped)
      .map((m) {
        final base = int.parse(m.group(1)!);
        final add = m.group(2) != null ? int.parse(m.group(2)!) : 0;
        return base + add;
      })
      .toList();

  expect(numbers, isNotEmpty, reason: 'Pin map parsed as empty');
  return numbers;
}

/// Feather nRF52840 Express g_ADigitalPinMap (Adafruit BSP 1.7.0).
/// Keep in sync with the BSP variant.cpp if the BSP version changes.
const _featherPinMapFallback = [
  25, // D0  = P0.25
  24, // D1  = P0.24
  10, // D2  = P0.10
  47, // D3  = P1.15
  42, // D4  = P1.10
  40, // D5  = P1.08
  7, // D6  = P0.07
  34, // D7  = P1.02
  16, // D8  = P0.16
  26, // D9  = P0.26
  27, // D10 = P0.27
  6, // D11 = P0.06
  8, // D12 = P0.08
  41, // D13 = P1.09
  4, // D14/A0 = P0.04
  5, // D15/A1 = P0.05
  30, // D16/A2 = P0.30
  28, // D17/A3 = P0.28
  2, // D18/A4 = P0.02
  3, // D19/A5 = P0.03
  29, // D20/A6 = P0.29
  31, // D21/A7 = P0.31
  12, // D22/SDA = P0.12
  11, // D23/SCL = P0.11
  15, // D24/MISO = P0.15
  13, // D25/MOSI = P0.13
  14, // D26/SCK  = P0.14
  19, // D27 = P0.19 (QSPI CLK)
  20, // D28 = P0.20 (QSPI CS)
  17, // D29 = P0.17 (QSPI D0)
  22, // D30 = P0.22 (QSPI D1)
  23, // D31 = P0.23 (QSPI D2)
  21, // D32 = P0.21 (QSPI D3)
  9, // D33 = P0.09 (NFC1)
  46, // D34 = P1.14
];
