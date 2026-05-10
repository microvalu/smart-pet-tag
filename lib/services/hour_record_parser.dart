import 'dart:typed_data';

/// Parsed `HourRecord` v4 (MLP) — the only on-wire shape this app understands.
///
/// 15-byte little-endian layout (see `docs/mlp-spec.md`):
/// `[ ver(=4) | year LE | month | day | hour | active_sec LE | rest_sec LE |
///   total_sec LE | activity_index | temperature | battery ]`
class HourRecordParsed {
  final int version;
  final int year;
  final int month;
  final int day;
  final int hour;
  final int activeSec;
  final int restSec;
  final int totalSec;

  /// 0..100, computed on-device as `round(activeSec * 100 / totalSec)`.
  final int activityIndex;
  final int? temperature;
  final int? batteryEncoded;

  const HourRecordParsed({
    required this.version,
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.activeSec,
    required this.restSec,
    required this.totalSec,
    required this.activityIndex,
    this.temperature,
    this.batteryEncoded,
  });

  bool get isEndMarker =>
      version == 0 &&
      year == 0 &&
      month == 0 &&
      day == 0 &&
      hour == 0 &&
      activeSec == 0 &&
      restSec == 0 &&
      totalSec == 0 &&
      activityIndex == 0;

  /// Decoded cell voltage in mV, or `null` when the firmware couldn't
  /// produce a trustworthy reading.
  ///
  /// Firmware writes [batteryUnknownEncoded] (`0xFF`, 255) when the SAADC
  /// returns a value below REG0's hold-up — those samples must be
  /// artifacts (the chip wouldn't be running otherwise) rather than the
  /// real cell state, so we surface them as "unknown" instead of decoding
  /// them through the regular offset/scale formula. Callers should treat
  /// `null` as "show `--%`", not "0 %". See #45.
  int? get batteryMv {
    final enc = batteryEncoded;
    if (enc == null || enc == HourRecordParser.batteryUnknownEncoded) {
      return null;
    }
    return 2000 + enc * 10;
  }

  int get activeMin => (activeSec / 60).round();
  int get restMin => (restSec / 60).round();
  int get totalMin => (totalSec / 60).round();

  @override
  String toString() =>
      'HourRecord(v$version $year-$month-$day ${hour}h '
      'A=${activeSec}s R=${restSec}s (${totalSec}s) idx=$activityIndex '
      'T=$temperature°C bat=$batteryMv mV)';
}

class HourRecordParser {
  /// MLP v4 record size — the only size we accept.
  static const int recordSize = 15;

  /// Backwards-compatible alias used by some callers.
  static const int recordSizeV4 = recordSize;

  /// Wire-format sentinel for "battery read was an artifact, ignore" —
  /// must agree with `BATTERY_ENCODED_UNKNOWN` in
  /// `hardware/firmware/config.h`. See `HourRecordParsed.batteryMv` for
  /// why this exists (#45).
  static const int batteryUnknownEncoded = 0xFF;

  static HourRecordParsed? parseV4(List<int> bytes) {
    if (bytes.length != recordSize) return null;
    final data = Uint8List.fromList(bytes);
    final view = ByteData.sublistView(data);
    final version = data[0];
    if (version != 4 && version != 0) return null;
    return HourRecordParsed(
      version: version,
      year: view.getUint16(1, Endian.little),
      month: data[3],
      day: data[4],
      hour: data[5],
      activeSec: view.getUint16(6, Endian.little),
      restSec: view.getUint16(8, Endian.little),
      totalSec: view.getUint16(10, Endian.little),
      activityIndex: data[12],
      temperature: view.getInt8(13),
      batteryEncoded: data[14],
    );
  }

  static HourRecordParsed? parse(List<int> bytes) {
    if (bytes.length != recordSize) return null;
    return parseV4(bytes);
  }

  static bool isEndMarkerBytes(List<int> bytes) {
    if (bytes.length != recordSize) return false;
    return bytes.every((b) => b == 0);
  }
}
