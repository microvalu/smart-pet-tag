import 'dart:typed_data';

/// Parsed fields from a firmware HourRecord binary payload.
class HourRecordParsed {
  final int year;
  final int month;
  final int day;
  final int hour;
  final int sleepPct;
  final int walkPct;
  final int runPct;
  final int turns;

  const HourRecordParsed({
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.sleepPct,
    required this.walkPct,
    required this.runPct,
    required this.turns,
  });

  bool get isEndMarker =>
      year == 0 && month == 0 && day == 0 && hour == 0 && sleepPct == 0;

  @override
  String toString() =>
      'HourRecord($year-$month-$day ${hour}h S=$sleepPct% W=$walkPct% R=$runPct% T=$turns)';
}

/// Parses binary HourRecord payloads from firmware BLE notifications.
///
/// Wire format must match the C struct in types.h exactly.
/// Contract validated by test/protocol/hour_record_vectors.json.
class HourRecordParser {
  static const int recordSizeV0 = 7;

  /// Parses a 7-byte v0 HourRecord (current firmware format).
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
      year: year,
      month: month,
      day: day,
      hour: hour,
      sleepPct: sleepPct,
      walkPct: walkPct,
      runPct: runPct,
      turns: turns,
    );
  }

  /// Parses a HourRecord payload, detecting format by length.
  static HourRecordParsed? parse(List<int> bytes) {
    switch (bytes.length) {
      case recordSizeV0:
        return parseV0(bytes);
      default:
        return null;
    }
  }
}
