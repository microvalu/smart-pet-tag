import 'dart:typed_data';

class HourRecordParsed {
  final int version;
  final int year;
  final int month;
  final int day;
  final int hour;
  final int sleepSec;
  final int walkSec;
  final int runSec;
  final int totalSec;
  final int steps;
  final int? posChanges;
  final int? temperature;
  final int? batteryEncoded;

  const HourRecordParsed({
    required this.version,
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.sleepSec,
    required this.walkSec,
    required this.runSec,
    this.totalSec = 3600,
    this.steps = 0,
    this.posChanges,
    this.temperature,
    this.batteryEncoded,
  });

  bool get isEndMarker =>
      year == 0 && month == 0 && day == 0 && hour == 0 && sleepSec == 0;

  int? get batteryMv =>
      batteryEncoded != null ? 2000 + batteryEncoded! * 10 : null;

  int get sleepMin => (sleepSec / 60).round();
  int get walkMin => (walkSec / 60).round();
  int get runMin => (runSec / 60).round();
  int get totalMin => (totalSec / 60).round();

  @override
  String toString() =>
      'HourRecord(v$version $year-$month-$day ${hour}h '
      'S=${sleepSec}s W=${walkSec}s R=${runSec}s (${totalSec}s) '
      'steps=$steps T=$temperature°C bat=$batteryMv mV)';
}

class HourRecordParser {
  static const int recordSizeV0 = 7;
  static const int recordSizeV1 = 14;
  static const int recordSizeV3 = 18;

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
    int runPct = 100 - sleepPct - walkPct;
    if (runPct < 0) runPct = 0;
    return HourRecordParsed(
      version: 0,
      year: year,
      month: month,
      day: day,
      hour: hour,
      sleepSec: (sleepPct * 36),
      walkSec: (walkPct * 36),
      runSec: (runPct * 36),
      posChanges: packed & 0x03,
    );
  }

  static HourRecordParsed? parseV1(List<int> bytes) {
    if (bytes.length != recordSizeV1) return null;
    final data = Uint8List.fromList(bytes);
    final view = ByteData.sublistView(data);
    if (data[0] != 1) return null;
    return HourRecordParsed(
      version: 1,
      year: view.getUint16(1, Endian.little),
      month: data[3],
      day: data[4],
      hour: data[5],
      sleepSec: (data[6] * 36),
      walkSec: (data[7] * 36),
      runSec: (data[8] * 36),
      steps: view.getUint16(9, Endian.little),
      posChanges: data[11],
      temperature: view.getInt8(12),
      batteryEncoded: data[13],
    );
  }

  static HourRecordParsed? parseV2(List<int> bytes) {
    if (bytes.length != recordSizeV1) return null;
    final data = Uint8List.fromList(bytes);
    final view = ByteData.sublistView(data);
    if (data[0] != 2) return null;
    return HourRecordParsed(
      version: 2,
      year: view.getUint16(1, Endian.little),
      month: data[3],
      day: data[4],
      hour: data[5],
      sleepSec: data[6] * 60,
      walkSec: data[7] * 60,
      runSec: data[8] * 60,
      totalSec: data[11] * 60,
      steps: view.getUint16(9, Endian.little),
      temperature: view.getInt8(12),
      batteryEncoded: data[13],
    );
  }

  static HourRecordParsed? parseV3(List<int> bytes) {
    if (bytes.length != recordSizeV3) return null;
    final data = Uint8List.fromList(bytes);
    final view = ByteData.sublistView(data);
    if (data[0] != 3) return null;
    return HourRecordParsed(
      version: 3,
      year: view.getUint16(1, Endian.little),
      month: data[3],
      day: data[4],
      hour: data[5],
      sleepSec: view.getUint16(6, Endian.little),
      walkSec: view.getUint16(8, Endian.little),
      runSec: view.getUint16(10, Endian.little),
      steps: view.getUint16(12, Endian.little),
      totalSec: view.getUint16(14, Endian.little),
      temperature: view.getInt8(16),
      batteryEncoded: data[17],
    );
  }

  static HourRecordParsed? parse(List<int> bytes) {
    switch (bytes.length) {
      case recordSizeV3:
        return parseV3(bytes);
      case recordSizeV1:
        final version = bytes[0];
        if (version == 2) return parseV2(bytes);
        return parseV1(bytes);
      case recordSizeV0:
        return parseV0(bytes);
      default:
        return null;
    }
  }

  static bool isEndMarkerBytes(List<int> bytes) {
    return bytes.every((b) => b == 0);
  }
}
