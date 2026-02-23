/// Parsed 55-byte daily log from PET-TRACKER-ROM tag (CompactDailyLog).
///
/// Binary layout: year(2), month(1), day(1), hour(1), minute(1), second(1),
/// hours[24](2 each) with packed: sleep% 7b, walk% 7b, turns 2b.
class TagDailyLog {
  TagDailyLog({
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.minute,
    required this.second,
    required this.hours,
  });

  final int year;
  final int month;
  final int day;
  final int hour;
  final int minute;
  final int second;

  /// Per-hour data: index 0 = hour 0, etc. Each entry: sleep%, walk%, turns.
  final List<TagHourSlot> hours;

  String get dateString =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
  String get timeString =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:${second.toString().padLeft(2, '0')}';

  /// Parse 55-byte payload from tag. Returns null if length != 55.
  static TagDailyLog? fromBytes(List<int> bytes) {
    if (bytes.length != 55) return null;
    final y = (bytes[1] << 8) | bytes[0];
    final mo = bytes[2];
    final d = bytes[3];
    final h = bytes[4];
    final mi = bytes[5];
    final s = bytes[6];
    final hourSlots = <TagHourSlot>[];
    for (int i = 0; i < 24; i++) {
      final lo = bytes[7 + i * 2];
      final hi = bytes[7 + i * 2 + 1];
      final packed = (hi << 8) | lo; // little-endian <24H
      final sleepP = (packed >> 9) & 0x7F;
      final walkP = (packed >> 2) & 0x7F;
      final turns = packed & 0x03;
      int runP = 100 - (sleepP + walkP);
      if (runP < 0) runP = 0;
      hourSlots.add(
        TagHourSlot(
          sleepPercent: sleepP,
          walkPercent: walkP,
          runPercent: runP,
          turns: turns,
        ),
      );
    }
    return TagDailyLog(
      year: y,
      month: mo,
      day: d,
      hour: h,
      minute: mi,
      second: s,
      hours: hourSlots,
    );
  }
}

/// One hour slot in [TagDailyLog]: sleep %, walk %, run % (derived), turn count (0–3).
///
/// Matches Python gateway: run_pct = 100 - (sleep_pct + walk_pct), clamped to 0.
class TagHourSlot {
  const TagHourSlot({
    required this.sleepPercent,
    required this.walkPercent,
    required this.runPercent,
    required this.turns,
  });

  final int sleepPercent;
  final int walkPercent;

  /// Derived: 100 - sleep - walk (clamped to 0). Not stored on tag.
  final int runPercent;
  final int turns;
}
