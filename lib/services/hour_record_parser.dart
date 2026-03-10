import 'dart:typed_data';

/// Parsed fields from a firmware HourRecord binary payload.
class HourRecordParsed {
  final int version;
  final int year;
  final int month;
  final int day;
  final int hour;
  final int sleepPct;
  final int walkPct;
  final int runPct;
  final int steps;
  final int posChanges;
  final int? temperature;
  final int? batteryEncoded;

  const HourRecordParsed({
    required this.version,
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.sleepPct,
    required this.walkPct,
    required this.runPct,
    this.steps = 0,
    this.posChanges = 0,
    this.temperature,
    this.batteryEncoded,
  });

  bool get isEndMarker =>
      year == 0 && month == 0 && day == 0 && hour == 0 && sleepPct == 0;

  /// Battery voltage in millivolts, decoded from 10mV-offset encoding.
  int? get batteryMv =>
      batteryEncoded != null ? 2000 + batteryEncoded! * 10 : null;

  @override
  String toString() =>
      'HourRecord(v$version $year-$month-$day ${hour}h '
      'S=$sleepPct% W=$walkPct% R=$runPct% '
      'steps=$steps pos=$posChanges T=$temperature°C bat=$batteryMv mV)';
}

/// Parses binary HourRecord payloads from firmware BLE notifications.
///
/// Wire format must match the C struct in types.h exactly.
/// Contract validated by test/protocol/hour_record_vectors.json.
class HourRecordParser {
  static const int recordSizeV0 = 7;
  static const int recordSizeV1 = 14;

  /// Parses a 7-byte v0 HourRecord (legacy firmware format).
  ///
  /// Layout: [year:2 LE][month:1][day:1][hour:1][packed:2 LE]
  /// Packed: sleep%(7b) << 9 | walk%(7b) << 2 | turns(2b)
  static HourRecordParsed? parseV0(List<int> bytes) {
    if (bytes.length != recordSizeV0) return null;

    final data = Uint8List.fromList(bytes);
    final view = ByteData.sublistView(data);

    final year = view.getUint16(0, Endian.little);
    final month = data[2];
    final day = data[3];
    final hour = data[4];
    final packed = view.getUint16(5, Endian.little);

    final sleepPct = (packed >> 9) & 0x7F;
    final walkPct = (packed >> 2) & 0x7F;
    final turns = packed & 0x03;
    int runPct = 100 - sleepPct - walkPct;
    if (runPct < 0) runPct = 0;

    return HourRecordParsed(
      version: 0,
      year: year,
      month: month,
      day: day,
      hour: hour,
      sleepPct: sleepPct,
      walkPct: walkPct,
      runPct: runPct,
      posChanges: turns,
    );
  }

  /// Parses a 14-byte v1 HourRecord.
  ///
  /// Layout: [version:1][year:2 LE][month:1][day:1][hour:1]
  ///         [sleep:1][walk:1][run:1][steps:2 LE]
  ///         [pos_changes:1][temperature:1 signed][battery:1]
  static HourRecordParsed? parseV1(List<int> bytes) {
    if (bytes.length != recordSizeV1) return null;

    final data = Uint8List.fromList(bytes);
    final view = ByteData.sublistView(data);

    final version = data[0];
    if (version != 1) return null;

    return HourRecordParsed(
      version: version,
      year: view.getUint16(1, Endian.little),
      month: data[3],
      day: data[4],
      hour: data[5],
      sleepPct: data[6],
      walkPct: data[7],
      runPct: data[8],
      steps: view.getUint16(9, Endian.little),
      posChanges: data[11],
      temperature: view.getInt8(12),
      batteryEncoded: data[13],
    );
  }

  /// Parses a HourRecord payload, detecting format by length.
  static HourRecordParsed? parse(List<int> bytes) {
    switch (bytes.length) {
      case recordSizeV1:
        return parseV1(bytes);
      case recordSizeV0:
        return parseV0(bytes);
      default:
        return null;
    }
  }

  /// Checks if a payload is an end marker (all zeros).
  static bool isEndMarkerBytes(List<int> bytes) {
    return bytes.every((b) => b == 0);
  }
}
