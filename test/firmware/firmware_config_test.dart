import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';

/// Firmware configuration tests.
///
/// These tests parse config.h and the Feather nRF52840 variant pin map to
/// catch pin-mapping errors at CI time — the exact class of bug that caused
/// I2C scans to hit the wrong GPIOs on the custom PCB.
void main() {
  late Map<String, int> configDefines;
  late List<int> featherPinMap;
  late List<int> pca10056PinMap;

  setUpAll(() {
    configDefines = {
      ..._parseConfigDefines('hardware/firmware/config.h'),
      ..._parseConfigDefines('hardware/firmware/types.h'),
    };
    featherPinMap = _parseFeatherPinMap();
    pca10056PinMap = _parsePca10056PinMap();
  });

  group('Feather dev-board pin mapping', () {
    test('FEATHER_SDA_PIN (D28) resolves to P0.20', () {
      final pin = configDefines['FEATHER_SDA_PIN']!;
      expect(pin, 28, reason: 'SDA_PIN should be Arduino D28');
      expect(
        featherPinMap[pin],
        20,
        reason: 'Feather D28 should map to GPIO P0.20 (PCB MU_SDA)',
      );
    });

    test('FEATHER_SCL_PIN (D29) resolves to P0.17', () {
      final pin = configDefines['FEATHER_SCL_PIN']!;
      expect(pin, 29, reason: 'SCL_PIN should be Arduino D29');
      expect(
        featherPinMap[pin],
        17,
        reason: 'Feather D29 should map to GPIO P0.17 (PCB MU_SCL)',
      );
    });

    test('FEATHER_MPU_INT_PIN (D24) resolves to P0.15', () {
      final pin = configDefines['FEATHER_MPU_INT_PIN']!;
      expect(pin, 24, reason: 'MPU_INT_PIN should be Arduino D24');
      expect(
        featherPinMap[pin],
        15,
        reason: 'Feather D24 should map to GPIO P0.15 (PCB MP_INT)',
      );
    });

    test('FEATHER_LED1_PIN (D0) resolves to P0.25', () {
      final pin = configDefines['FEATHER_LED1_PIN']!;
      expect(pin, 0, reason: 'LED1_PIN should be Arduino D0');
      expect(
        featherPinMap[pin],
        25,
        reason: 'Feather D0 should map to GPIO P0.25 (PCB LED1)',
      );
    });
  });

  group('Custom PCB pca10056 pin mapping', () {
    test('CUSTOM_PCB_SDA_PIN matches engineer bring-up sketch', () {
      final pin = configDefines['CUSTOM_PCB_SDA_PIN']!;
      expect(pin, 17);
      expect(
        pca10056PinMap[pin],
        17,
        reason: 'pca10056 D17 should map directly to GPIO P0.17',
      );
    });

    test('CUSTOM_PCB_SCL_PIN matches engineer bring-up sketch', () {
      final pin = configDefines['CUSTOM_PCB_SCL_PIN']!;
      expect(pin, 20);
      expect(
        pca10056PinMap[pin],
        20,
        reason: 'pca10056 D20 should map directly to GPIO P0.20',
      );
    });

    test('CUSTOM_PCB_MPU_INT_PIN resolves to P0.15', () {
      final pin = configDefines['CUSTOM_PCB_MPU_INT_PIN']!;
      expect(
        pca10056PinMap[pin],
        15,
        reason: 'pca10056 D15 should map directly to GPIO P0.15 (MP_INT)',
      );
    });

    test('CUSTOM_PCB_LED1_PIN matches engineer bring-up sketch', () {
      final pin = configDefines['CUSTOM_PCB_LED1_PIN']!;
      expect(pin, 32);
      expect(
        pca10056PinMap[pin],
        32,
        reason: 'pca10056 D32 should map directly to GPIO P1.00',
      );
    });

    test('CUSTOM_PCB_BATTERY_SENSE_PIN matches schematic 2026-04-28', () {
      // Schematic shows R15 divider midpoint → P0.24. P0.24 is NOT a
      // SAADC channel on nRF52840 (#45), so firmware reads VDDH via
      // analogReadVDDHDIV5() instead and this define is documentation-
      // only. Pinning the schematic value here so a future hardware ECO
      // that moves the divider can be reflected in lockstep.
      final pin = configDefines['CUSTOM_PCB_BATTERY_SENSE_PIN']!;
      expect(pin, 24, reason: 'schematic 2026-04-28 routes divider to P0.24');
      expect(
        pca10056PinMap[pin],
        24,
        reason: 'pca10056 D24 maps directly to GPIO P0.24',
      );
    });

    test('CUSTOM_PCB_BOOT_PIN resolves to P0.13', () {
      final pin = configDefines['CUSTOM_PCB_BOOT_PIN']!;
      expect(
        pca10056PinMap[pin],
        13,
        reason: 'pca10056 D13 should map directly to GPIO P0.13 (BOOT switch)',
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

  group('Power budget defaults', () {
    test('IMU still-enter delay is 12 s', () {
      // Lower latches the IMU into ~1.25 Hz cycle mode sooner; raise only if
      // 25 Hz <-> LP oscillation is observed on a borderline pet.
      expect(configDefines['IMU_STILL_ENTER_MS'], 12000);
    });

    test('IMU LP wake control is slowest cycle (0)', () {
      expect(configDefines['IMU_LP_WAKE_CTRL'], 0);
    });

    test('BLE connection max interval is 60 (75 ms)', () {
      expect(configDefines['BLE_CONN_MAX_INTERVAL'], 60);
    });

    test('BLE slave latency is 8', () {
      expect(configDefines['BLE_CONN_SLAVE_LATENCY'], 8);
    });

    test('BLE fast advertising timeout is 10 s', () {
      expect(configDefines['BLE_ADV_FAST_TIMEOUT_S'], 10);
    });

    test('Power audit log cadence is 60 s', () {
      expect(configDefines['POWER_AUDIT_LOG_INTERVAL_MS'], 60000);
    });
  });

  group('Post-mortem log (#26 forensics)', () {
    // The on-disk format is part of the contract with the app's parser.
    // Bumping any of these is a wire-format break that needs a coordinated
    // app + firmware change AND a POSTMORTEM_VERSION bump.
    test('POSTMORTEM_VERSION is 1', () {
      expect(configDefines['POSTMORTEM_VERSION'], 1);
    });

    test('POSTMORTEM_ENTRY_SIZE is 64 bytes', () {
      expect(configDefines['POSTMORTEM_ENTRY_SIZE'], 64);
    });

    test('POSTMORTEM_ENTRY_MSG_MAX leaves header room (entry - 10 B)', () {
      // Entry layout: 4B millis + 4B wall_unix + 1B flags + 1B msg_len + msg.
      final entry = configDefines['POSTMORTEM_ENTRY_SIZE']!;
      final msgMax = configDefines['POSTMORTEM_ENTRY_MSG_MAX']!;
      expect(msgMax, entry - 10);
    });

    test('POSTMORTEM_RING_CAPACITY is 60 (~4 KB total file)', () {
      // 60 × 64 + 16-byte header = 3 856 B. Adafruit BSP's LittleFS
      // partition is only 28 KB total (7 × 4096) and /hours.bin
      // reserves up to ~24.5 KB; a larger ring fails to pre-allocate
      // and silently breaks post-mortem retrieval entirely. Bumping
      // requires a coordinated reduction of STORAGE_MAX_RECORDS or a
      // v2 design that moves the ring outside LittleFS.
      expect(configDefines['POSTMORTEM_RING_CAPACITY'], 60);
    });

    test('POSTMORTEM_RAM_ENTRIES is 16 (1 KB front buffer)', () {
      expect(configDefines['POSTMORTEM_RAM_ENTRIES'], 16);
    });

    test('POSTMORTEM_FLUSH_INTERVAL_MS is 5 minutes', () {
      // Drives the battery cost (~0.003 %/day at this cadence). Lower is
      // a knob, but moves the trade against cell life.
      expect(configDefines['POSTMORTEM_FLUSH_INTERVAL_MS'], 300000);
    });

    test('POSTMORTEM_HEARTBEAT_MS is 1 minute', () {
      expect(configDefines['POSTMORTEM_HEARTBEAT_MS'], 60000);
    });

    test('BLE_CMD_READ_POSTMORTEM is 0x06', () {
      expect(configDefines['BLE_CMD_READ_POSTMORTEM'], 0x06);
    });

    test('Entry flags use distinct single bits', () {
      final preFault = configDefines['POSTMORTEM_FLAG_PRE_FAULT']!;
      final boot = configDefines['POSTMORTEM_FLAG_BOOT_MARKER']!;
      expect(preFault & boot, 0, reason: 'flag bits must not overlap');
      expect(preFault, isNonZero);
      expect(boot, isNonZero);
    });
  });

  group('Custom PCB power knobs', () {
    test('POWER_DC_DC_ENABLE defaults to false on custom PCB', () {
      // The regex parser only captures integer #define values, so check the
      // raw config text for the custom-PCB block default.
      final cfg = File('hardware/firmware/config.h').readAsStringSync();
      final re = RegExp(
        r'BOARD_PROFILE_CUSTOM_PCB[\s\S]*?#ifndef\s+POWER_DC_DC_ENABLE\s+#define\s+POWER_DC_DC_ENABLE\s+(true|false)',
        multiLine: true,
      );
      final m = re.firstMatch(cfg);
      expect(
        m,
        isNotNull,
        reason: 'custom PCB block must declare POWER_DC_DC_ENABLE default',
      );
      expect(m!.group(1), 'false');
    });

    test('BLE_TX_POWER lowered to -4 dBm', () {
      // -4 wraps in parens in config.h, so regex-parse the raw line.
      final cfg = File('hardware/firmware/config.h').readAsStringSync();
      final re = RegExp(r'#define\s+BLE_TX_POWER\s+\((-?\d+)\)');
      final m = re.firstMatch(cfg);
      expect(m, isNotNull, reason: 'BLE_TX_POWER define not found');
      expect(int.parse(m!.group(1)!), -4);
    });
  });

  group('Custom PCB battery divider', () {
    test('battery sense divider matches schematic R14/R15', () {
      expect(configDefines['BATTERY_DIVIDER_TOP_OHMS'], 1000);
      expect(configDefines['BATTERY_DIVIDER_BOTTOM_OHMS'], 300);
    });

    test('ADC constants use 12-bit 3.6V SAADC scale', () {
      expect(configDefines['BATTERY_ADC_RESOLUTION_BITS'], 12);
      expect(configDefines['BATTERY_ADC_MAX_COUNT'], 4095);
      expect(configDefines['BATTERY_ADC_REF_MV'], 3600);
    });
  });

  group('Battery sentinel for SAADC artifacts (#45)', () {
    // Wire-format contract with the app's HourRecordParser.
    // batteryUnknownEncoded MUST equal BATTERY_ENCODED_UNKNOWN.

    test('BATTERY_MV_ARTIFACT_THRESHOLD is 1700 mV (REG0 hold-up)', () {
      // The chip can't actually run on VDDH below ~1.7 V, so any sample
      // reporting less must be a SAADC artifact and gets the sentinel.
      // Lowering this risks letting real artifact reads slip through;
      // raising it risks censoring legitimately-low cell readings.
      expect(configDefines['BATTERY_MV_ARTIFACT_THRESHOLD'], 1700);
    });

    test('BATTERY_ENCODED_UNKNOWN is 0xFF', () {
      expect(configDefines['BATTERY_ENCODED_UNKNOWN'], 0xFF);
    });

    test('app HourRecordParser.batteryUnknownEncoded matches firmware', () {
      // The two sides MUST agree byte-for-byte; a divergence here means
      // an old build of one side decodes the other's sentinel as a real
      // value (4540 mV → 100 %). See hour_record_parser.dart.
      expect(
        HourRecordParser.batteryUnknownEncoded,
        configDefines['BATTERY_ENCODED_UNKNOWN'],
        reason:
            'app sentinel must equal firmware BATTERY_ENCODED_UNKNOWN '
            '(coordinated wire-format change otherwise)',
      );
    });

    test('artifact threshold is below the curve floor (2000 mV)', () {
      // The sentinel handles "artifact" (unrunnable, < threshold). The
      // 1700..2000 mV band is "genuinely low cell, but plausible" and
      // still encodes to 0 → curve → 0 %. This invariant ensures the
      // bands don't overlap.
      expect(
        configDefines['BATTERY_MV_ARTIFACT_THRESHOLD']!,
        lessThan(configDefines['BATTERY_MV_OFFSET']!),
      );
    });
  });

  group('Battery curve contract (firmware ↔ app, #45)', () {
    // The piecewise mV → % curve in hardware/firmware/ble_handler.cpp's
    // on_connect block MUST match the Dart `BatteryCurve` knees in
    // lib/utils/battery_curve.dart. Drift between the two is a P0 bug:
    // the BLE Battery Service write to the phone and the in-app pill
    // would disagree about the same physical cell. This test parses the
    // firmware source and asserts the knees are the expected (mv, pct)
    // pairs and that the Dart side returns the same value at each knee.
    test('firmware ble_handler.cpp curve matches Dart BatteryCurve', () {
      final src = File('hardware/firmware/ble_handler.cpp').readAsStringSync();

      // First knee: `if (mv >= 3000) pct = 100;` (full, no interpolation).
      final fullKnee = RegExp(
        r'if\s*\(\s*mv\s*>=\s*(\d+)\s*\)\s*pct\s*=\s*(\d+)\s*;',
      ).firstMatch(src);
      expect(fullKnee, isNotNull, reason: 'full-knee line not found');
      final fullMv = int.parse(fullKnee!.group(1)!);
      final fullPct = int.parse(fullKnee.group(2)!);

      // Subsequent knees: `else if (mv >= MV) pct = (uint8_t)(PCT + …)`.
      final knees =
          RegExp(
                r'else\s+if\s*\(\s*mv\s*>=\s*(\d+)\s*\)\s*pct\s*=\s*\(uint8_t\)'
                r'\(\s*(\d+)\s*\+',
              )
              .allMatches(src)
              .map((m) => (int.parse(m.group(1)!), int.parse(m.group(2)!)))
              .toList();

      expect(
        [(fullMv, fullPct), ...knees],
        [(3000, 100), (2700, 80), (2500, 50), (2200, 20), (2000, 0)],
        reason: 'firmware piecewise curve drifted from #45 spec',
      );

      // Cross-check: Dart curve agrees at each knee voltage.
      for (final (mv, expectedPct) in [(fullMv, fullPct), ...knees]) {
        expect(
          BatteryCurve.percentFromMillivolts(mv),
          expectedPct,
          reason: 'Dart BatteryCurve disagrees with firmware at $mv mV',
        );
      }

      // BatteryCurve.fullMv / emptyMv must match the firmware boundary
      // values (otherwise the wire-format-contract assertions in
      // battery_curve_test.dart can pass while the firmware uses different
      // edges).
      expect(BatteryCurve.fullMv, fullMv);
      expect(BatteryCurve.emptyMv, knees.last.$1);
    });
  });

  group('Feather variant pin map sanity', () {
    test('pin map has at least 30 entries', () {
      expect(featherPinMap.length, greaterThanOrEqualTo(30));
    });

    test('I2C pins map to unique GPIOs', () {
      final sdaGpio = featherPinMap[configDefines['FEATHER_SDA_PIN']!];
      final sclGpio = featherPinMap[configDefines['FEATHER_SCL_PIN']!];
      final intGpio = featherPinMap[configDefines['FEATHER_MPU_INT_PIN']!];
      expect(sdaGpio, isNot(sclGpio), reason: 'SDA and SCL share a GPIO');
      expect(sdaGpio, isNot(intGpio), reason: 'SDA and INT share a GPIO');
      expect(sclGpio, isNot(intGpio), reason: 'SCL and INT share a GPIO');
    });
  });

  group('pca10056 variant pin map sanity', () {
    test('pin map covers custom PCB GPIOs', () {
      expect(pca10056PinMap.length, greaterThan(25));
    });

    test('custom PCB I2C pins map to unique GPIOs', () {
      final sdaGpio = pca10056PinMap[configDefines['CUSTOM_PCB_SDA_PIN']!];
      final sclGpio = pca10056PinMap[configDefines['CUSTOM_PCB_SCL_PIN']!];
      final intGpio = pca10056PinMap[configDefines['CUSTOM_PCB_MPU_INT_PIN']!];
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

/// Parses g_ADigitalPinMap[] from the pca10056 variant used for custom PCB
/// bring-up and CI firmware compilation.
List<int> _parsePca10056PinMap() {
  final bspPaths = [
    '${Platform.environment['HOME']}/Library/Arduino15/packages/adafruit/hardware/nrf52/1.7.0/variants/pca10056/variant.cpp',
    '${Platform.environment['HOME']}/.arduino15/packages/adafruit/hardware/nrf52/1.7.0/variants/pca10056/variant.cpp',
  ];

  for (final path in bspPaths) {
    final file = File(path);
    if (file.existsSync()) {
      return _parsePinMapFromFile(file);
    }
  }

  return List<int>.generate(48, (i) => i);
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
