import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_source.dart';

/// High-level API for fetching and locally caching firmware images.
///
/// Responsibilities:
/// - Pick the right channel via [FirmwareChannelService].
/// - Read the manifest via [FirmwareReleaseSource].
/// - Download the `.zip` bytes, sha256-verify, cache locally.
/// - Validate side-loaded `.zip`s for the dev path.
///
/// Does **not** know how to flash a tag — that lives in `BleService`.
class FirmwareReleaseService {
  FirmwareReleaseService({
    required FirmwareReleaseSource source,
    required FirmwareChannelService channelService,
    Directory? cacheDirOverride,
  }) : _source = source,
       _channelService = channelService,
       _cacheDirOverride = cacheDirOverride;

  final FirmwareReleaseSource _source;
  final FirmwareChannelService _channelService;
  final Directory? _cacheDirOverride;

  /// Fetch the latest release for the user's currently-selected channel.
  Future<FirmwareRelease?> fetchLatest() async {
    final channel = await _channelService.currentChannel();
    return _source.readManifest(channel);
  }

  /// Fetch the latest release for an explicit channel (used by the UI to
  /// preview a channel before switching).
  Future<FirmwareRelease?> fetchFor(FirmwareChannel channel) =>
      _source.readManifest(channel);

  /// Download the image to local cache and verify sha256. Returns the
  /// local [File]. Idempotent: skips download if a cached file with the
  /// matching hash already exists.
  Future<File> downloadAndVerify(FirmwareRelease release) async {
    final cached = await _cachedFileFor(release);
    if (await cached.exists() && await _verifyFile(cached, release.sha256)) {
      return cached;
    }
    final bytes = await _source.readBytes(release.storagePath);
    if (!_verifyBytes(bytes, release.sha256)) {
      throw FirmwareIntegrityException(
        expected: release.sha256,
        actual: _hexDigest(bytes),
        source: release.storagePath,
      );
    }
    await cached.create(recursive: true);
    await cached.writeAsBytes(bytes, flush: true);
    return cached;
  }

  /// Validate a side-loaded `.zip` for the dev channel. If [expectedSha256]
  /// is provided, the file must match; otherwise the file is accepted as-is
  /// (dev-only convenience).
  Future<File> validateSideLoad(
    File zip, {
    String? expectedSha256,
  }) async {
    if (!await zip.exists()) {
      throw ArgumentError('Side-load file does not exist: ${zip.path}');
    }
    if (expectedSha256 != null) {
      if (!await _verifyFile(zip, expectedSha256)) {
        final actual = _hexDigest(await zip.readAsBytes());
        throw FirmwareIntegrityException(
          expected: expectedSha256.toLowerCase(),
          actual: actual,
          source: zip.path,
        );
      }
    }
    return zip;
  }

  Future<File> _cachedFileFor(FirmwareRelease release) async {
    final root = _cacheDirOverride ?? await getApplicationCacheDirectory();
    final dir = Directory(p.join(root.path, 'firmware'));
    return File(
      p.join(dir.path, '${release.channel.wire}-${release.sha256}.zip'),
    );
  }

  Future<bool> _verifyFile(File file, String expectedHex) async {
    try {
      final bytes = await file.readAsBytes();
      return _verifyBytes(bytes, expectedHex);
    } catch (e) {
      debugPrint('firmware: cache verify failed: $e');
      return false;
    }
  }

  bool _verifyBytes(Uint8List bytes, String expectedHex) =>
      _hexDigest(bytes) == expectedHex.toLowerCase();

  String _hexDigest(List<int> bytes) =>
      crypto.sha256.convert(bytes).toString().toLowerCase();
}

class FirmwareIntegrityException implements Exception {
  FirmwareIntegrityException({
    required this.expected,
    required this.actual,
    required this.source,
  });

  final String expected;
  final String actual;
  final String source;

  @override
  String toString() =>
      'FirmwareIntegrityException(source=$source, expected=$expected, actual=$actual)';
}
