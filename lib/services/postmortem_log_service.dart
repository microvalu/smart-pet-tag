import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:smart_pet_tag/config/app_config.dart';

/// Parsed post-mortem log retrieved from a tag. Wire format defined in
/// `docs/postmortem-log-design.md` and implemented in
/// `hardware/firmware/postmortem.cpp`.
@immutable
class PostMortemFile {
  final PostMortemHeader header;
  final List<PostMortemEntry> entries;

  const PostMortemFile({required this.header, required this.entries});

  /// True when the on-disk format version is older or newer than the app
  /// expects. Caller should still display the raw entries (best-effort)
  /// but warn the user.
  bool get isVersionMismatch =>
      header.version != BleConfig.postMortemFormatVersion;
}

@immutable
class PostMortemHeader {
  final int magic;
  final int version;
  final int entrySize;
  final int ringCapacity;
  final int writeIndex;
  final int entryCount;
  final int bootCount;

  const PostMortemHeader({
    required this.magic,
    required this.version,
    required this.entrySize,
    required this.ringCapacity,
    required this.writeIndex,
    required this.entryCount,
    required this.bootCount,
  });

  bool get magicLooksValid => magic == BleConfig.postMortemMagic;
}

@immutable
class PostMortemEntry {
  /// `millis()` since the tag's most recent boot, captured when the entry
  /// was buffered.
  final int millisAtWrite;

  /// Wall-clock UNIX seconds when the entry was buffered, or `null` if the
  /// tag had never received a phone time-sync at that point.
  final int? wallUnix;

  /// Bit-set of flags. Most entries have `0`; boot markers and pre-fault
  /// entries are tagged so the app can render them differently.
  final int flags;

  /// UTF-8 message text. Trimmed of trailing nulls before construction.
  final String message;

  const PostMortemEntry({
    required this.millisAtWrite,
    required this.wallUnix,
    required this.flags,
    required this.message,
  });

  bool get isBootMarker => (flags & 0x02) != 0;
  bool get isPreFault => (flags & 0x01) != 0;

  DateTime? get wallTime => wallUnix == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(wallUnix! * 1000, isUtc: true);
}

/// Wire-format errors. Distinct exception so callers can display a
/// "tag returned malformed log" message instead of a generic transport
/// failure.
class PostMortemParseException implements Exception {
  final String message;
  const PostMortemParseException(this.message);

  @override
  String toString() => 'PostMortemParseException: $message';
}

/// Service for parsing the raw byte stream of a post-mortem retrieval into
/// a [PostMortemFile], persisting a per-pet/per-boot text rendering on
/// disk, and listing previously saved logs.
class PostMortemLogService {
  /// Subdirectory of the app documents directory for log storage.
  static const String _baseDirName = 'pet_logs';

  /// Parse the bytes returned by a successful [BleService.readPostMortem].
  ///
  /// Layout:
  ///   - 16-byte header (little-endian)
  ///   - up to `ring_capacity` 64-byte entries in chronological order
  ///   - 64-byte all-zero end marker
  ///
  /// The stream may end early if the BLE link dropped mid-retrieval; the
  /// caller is responsible for distinguishing "complete with end marker"
  /// from "aborted" via [BleService] state. This parser assumes the bytes
  /// it receives are the full payload (including the end marker on
  /// success); end marker is recognized and stripped.
  PostMortemFile parse(Uint8List bytes) {
    if (bytes.lengthInBytes < BleConfig.postMortemHeaderSize) {
      throw const PostMortemParseException('payload smaller than header');
    }

    final header = _parseHeader(bytes);

    if (!header.magicLooksValid) {
      throw PostMortemParseException(
        'bad magic 0x${header.magic.toRadixString(16)} '
        '(expected 0x${BleConfig.postMortemMagic.toRadixString(16)})',
      );
    }
    if (header.entrySize != BleConfig.postMortemEntrySize) {
      throw PostMortemParseException(
        'entry size mismatch: ${header.entrySize} '
        'vs expected ${BleConfig.postMortemEntrySize}',
      );
    }

    final entries = <PostMortemEntry>[];
    var offset = BleConfig.postMortemHeaderSize;
    final entrySize = BleConfig.postMortemEntrySize;

    while (offset + entrySize <= bytes.lengthInBytes) {
      final entryBytes = bytes.sublist(offset, offset + entrySize);
      offset += entrySize;

      if (_isEndMarker(entryBytes)) {
        break;
      }
      try {
        entries.add(_parseEntry(entryBytes));
      } on PostMortemParseException {
        rethrow;
      } catch (e, st) {
        debugPrint('postmortem: skipped bad entry: $e\n$st');
      }
    }

    return PostMortemFile(header: header, entries: entries);
  }

  PostMortemHeader _parseHeader(Uint8List bytes) {
    final view = ByteData.sublistView(bytes, 0, BleConfig.postMortemHeaderSize);
    return PostMortemHeader(
      magic: view.getUint32(0, Endian.little),
      version: view.getUint8(4),
      entrySize: view.getUint8(5),
      ringCapacity: view.getUint16(6, Endian.little),
      writeIndex: view.getUint16(8, Endian.little),
      entryCount: view.getUint16(10, Endian.little),
      bootCount: view.getUint32(12, Endian.little),
    );
  }

  PostMortemEntry _parseEntry(Uint8List bytes) {
    final view = ByteData.sublistView(bytes);
    final millis = view.getUint32(0, Endian.little);
    final wallRaw = view.getUint32(4, Endian.little);
    final flags = view.getUint8(8);
    final msgLen = view.getUint8(9);
    final maxMsg = BleConfig.postMortemEntrySize - 10;
    final actualLen = msgLen <= maxMsg ? msgLen : maxMsg;

    final msgBytes = bytes.sublist(10, 10 + actualLen);
    // The firmware null-pads the slot, but msgLen is authoritative; some
    // very-early-boot truncations could still leave junk past msgLen so
    // we trust the length field over the buffer.
    final message = utf8.decode(msgBytes, allowMalformed: true);

    return PostMortemEntry(
      millisAtWrite: millis,
      wallUnix: wallRaw == 0 ? null : wallRaw,
      flags: flags,
      message: message,
    );
  }

  bool _isEndMarker(Uint8List entryBytes) {
    for (final b in entryBytes) {
      if (b != 0) return false;
    }
    return true;
  }

  // --- Persistence ---

  /// Save a parsed log to disk under `<docs>/pet_logs/<petId>/<bootCount>.log`.
  /// Returns the [File] written. Overwrites any existing file at that path
  /// (a tag that retransmits the same boot's log will produce identical
  /// output, so overwrite is safe and idempotent).
  Future<File> saveLog(int petId, PostMortemFile log) async {
    final dir = await _petDir(petId);
    final fileName = '${log.header.bootCount.toString().padLeft(4, '0')}.log';
    final file = File(p.join(dir.path, fileName));
    await file.writeAsString(formatLogText(log));
    return file;
  }

  /// List previously saved logs for a pet, newest boot_count first.
  /// Returns an empty list if the directory doesn't exist yet.
  Future<List<File>> listLogs(int petId) async {
    final dir = await _petDir(petId, create: false);
    if (!await dir.exists()) return [];
    final entries = await dir.list().toList();
    final files = entries.whereType<File>().where((f) {
      return p.extension(f.path) == '.log';
    }).toList();
    files.sort((a, b) => b.path.compareTo(a.path)); // newest first
    return files;
  }

  /// Highest `boot_count` previously saved for [petId], or `null` if none.
  /// Used by the app to decide whether a fresh retrieval is needed: if the
  /// tag's current `boot_count` exceeds this, there's new content to pull.
  Future<int?> getMaxBootCount(int petId) async {
    final files = await listLogs(petId);
    if (files.isEmpty) return null;
    final names = files.map((f) => p.basenameWithoutExtension(f.path));
    int? max;
    for (final n in names) {
      final v = int.tryParse(n);
      if (v != null && (max == null || v > max)) max = v;
    }
    return max;
  }

  /// Render the parsed log as plain UTF-8 text, one line per entry.
  /// Format: `[T+<seconds>s wall=<iso> f=0xXX] <message>` — a stable line
  /// shape so users can grep saved logs from a shared bug report.
  String formatLogText(PostMortemFile log) {
    final buf = StringBuffer();
    final h = log.header;
    buf.writeln(
      '# post-mortem log v${h.version} '
      'boot=${h.bootCount} '
      'entries=${h.entryCount}/${h.ringCapacity} '
      'write_index=${h.writeIndex}',
    );
    buf.writeln('# ${log.entries.length} entries shown');
    for (final e in log.entries) {
      final tSec = (e.millisAtWrite / 1000).toStringAsFixed(3);
      final wall = e.wallTime?.toIso8601String() ?? 'unsynced';
      final flagsHex = e.flags.toRadixString(16).padLeft(2, '0');
      buf.writeln(
        '[T+${tSec}s wall=$wall f=0x$flagsHex] ${e.message}',
      );
    }
    return buf.toString();
  }

  Future<Directory> _petDir(int petId, {bool create = true}) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, _baseDirName, petId.toString()));
    if (create && !await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}
