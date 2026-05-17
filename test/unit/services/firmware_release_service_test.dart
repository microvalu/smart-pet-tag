import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_service.dart';
import 'package:smart_pet_tag/services/firmware_release_source.dart';

class _InMemorySource implements FirmwareReleaseSource {
  _InMemorySource();

  final Map<FirmwareChannel, FirmwareRelease> manifests = {};
  final Map<String, Uint8List> bytesByPath = {};
  int readBytesCalls = 0;

  @override
  Future<FirmwareRelease?> readManifest(FirmwareChannel channel) async =>
      manifests[channel];

  @override
  Future<Uint8List> readBytes(String storagePath) async {
    readBytesCalls++;
    final bytes = bytesByPath[storagePath];
    if (bytes == null) {
      throw StateError('no bytes for $storagePath');
    }
    return bytes;
  }
}

String _sha256Hex(List<int> bytes) =>
    crypto.sha256.convert(bytes).toString().toLowerCase();

FirmwareRelease _makeRelease({
  required FirmwareChannel channel,
  required String storagePath,
  required String sha256,
  String version = '0.2.0',
}) => FirmwareRelease(
  channel: channel,
  version: version,
  storagePath: storagePath,
  sha256: sha256,
  publishedAt: DateTime.utc(2026, 5, 17),
);

void main() {
  late Directory cacheDir;
  late _InMemorySource source;
  late FirmwareChannelService channelService;
  late FirmwareReleaseService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cacheDir = await Directory.systemTemp.createTemp('fw_cache_');
    source = _InMemorySource();
    channelService = FirmwareChannelService(
      prefs: await SharedPreferences.getInstance(),
    );
    service = FirmwareReleaseService(
      source: source,
      channelService: channelService,
      cacheDirOverride: cacheDir,
    );
  });

  tearDown(() async {
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }
  });

  group('fetchLatest', () {
    test('delegates to the currently-selected channel', () async {
      final prod = _makeRelease(
        channel: FirmwareChannel.prod,
        storagePath: 'firmware/prod/v0.2.0/petrom.zip',
        sha256: _sha256Hex([1, 2, 3]),
      );
      final dev = _makeRelease(
        channel: FirmwareChannel.dev,
        storagePath: 'firmware/dev/v0.2.0-dev-abc/petrom.zip',
        sha256: _sha256Hex([4, 5, 6]),
        version: '0.2.0-dev-abc',
      );
      source.manifests[FirmwareChannel.prod] = prod;
      source.manifests[FirmwareChannel.dev] = dev;

      expect((await service.fetchLatest())?.version, '0.2.0');

      await channelService.setChannel(FirmwareChannel.dev);
      expect((await service.fetchLatest())?.version, '0.2.0-dev-abc');
    });

    test('returns null when source has no manifest', () async {
      expect(await service.fetchLatest(), isNull);
    });
  });

  group('downloadAndVerify', () {
    test('writes the image to cache and the file matches the hash',
        () async {
      final bytes = Uint8List.fromList([10, 20, 30, 40, 50]);
      final hash = _sha256Hex(bytes);
      final release = _makeRelease(
        channel: FirmwareChannel.prod,
        storagePath: 'firmware/prod/v0.2.0/petrom.zip',
        sha256: hash,
      );
      source.bytesByPath[release.storagePath] = bytes;

      final file = await service.downloadAndVerify(release);
      expect(await file.exists(), isTrue);
      expect(await file.readAsBytes(), bytes);
    });

    test('throws on sha256 mismatch and does not write the file', () async {
      final bytes = Uint8List.fromList([1, 1, 1, 1]);
      final release = _makeRelease(
        channel: FirmwareChannel.prod,
        storagePath: 'firmware/prod/v0.2.0/petrom.zip',
        sha256: _sha256Hex([9, 9, 9]), // deliberately wrong
      );
      source.bytesByPath[release.storagePath] = bytes;

      await expectLater(
        service.downloadAndVerify(release),
        throwsA(isA<FirmwareIntegrityException>()),
      );
    });

    test('idempotent: a second call reuses the cached file', () async {
      final bytes = Uint8List.fromList([7, 7, 7, 7]);
      final release = _makeRelease(
        channel: FirmwareChannel.prod,
        storagePath: 'firmware/prod/v0.2.0/petrom.zip',
        sha256: _sha256Hex(bytes),
      );
      source.bytesByPath[release.storagePath] = bytes;

      await service.downloadAndVerify(release);
      await service.downloadAndVerify(release);
      expect(source.readBytesCalls, 1);
    });

    test('different sha256 lands at a different cache path', () async {
      final bytesA = Uint8List.fromList([1, 2, 3]);
      final bytesB = Uint8List.fromList([4, 5, 6]);
      final releaseA = _makeRelease(
        channel: FirmwareChannel.prod,
        storagePath: 'firmware/prod/a/petrom.zip',
        sha256: _sha256Hex(bytesA),
      );
      final releaseB = _makeRelease(
        channel: FirmwareChannel.prod,
        storagePath: 'firmware/prod/b/petrom.zip',
        sha256: _sha256Hex(bytesB),
      );
      source.bytesByPath[releaseA.storagePath] = bytesA;
      source.bytesByPath[releaseB.storagePath] = bytesB;

      final fileA = await service.downloadAndVerify(releaseA);
      final fileB = await service.downloadAndVerify(releaseB);
      expect(fileA.path, isNot(fileB.path));
    });
  });

  group('validateSideLoad', () {
    test('accepts the file when no expected hash is given', () async {
      final tmp = File('${cacheDir.path}/local.zip');
      await tmp.writeAsBytes([0, 1, 2, 3]);
      final result = await service.validateSideLoad(tmp);
      expect(result.path, tmp.path);
    });

    test('passes when the file matches the expected hash', () async {
      final tmp = File('${cacheDir.path}/local.zip');
      final bytes = [11, 22, 33];
      await tmp.writeAsBytes(bytes);
      final result = await service.validateSideLoad(
        tmp,
        expectedSha256: _sha256Hex(bytes),
      );
      expect(result.path, tmp.path);
    });

    test('throws on hash mismatch', () async {
      final tmp = File('${cacheDir.path}/local.zip');
      await tmp.writeAsBytes([1, 2, 3]);
      await expectLater(
        service.validateSideLoad(tmp, expectedSha256: _sha256Hex([9, 9])),
        throwsA(isA<FirmwareIntegrityException>()),
      );
    });

    test('throws when the file does not exist', () async {
      await expectLater(
        service.validateSideLoad(File('${cacheDir.path}/missing.zip')),
        throwsArgumentError,
      );
    });
  });

  group('FirmwareRelease.fromManifest', () {
    test('parses a well-formed prod manifest', () {
      final data = <String, dynamic>{
        'version': '0.2.0',
        'storagePath': 'firmware/prod/v0.2.0/petrom.zip',
        'sha256': 'a' * 64,
        'publishedAt': '2026-05-17T00:00:00.000Z',
        'releaseNotes': 'fixes',
      };
      final r = FirmwareRelease.fromManifest(
        data,
        channel: FirmwareChannel.prod,
      );
      expect(r, isNotNull);
      expect(r!.version, '0.2.0');
      expect(r.releaseNotes, 'fixes');
      expect(r.channel, FirmwareChannel.prod);
    });

    test('returns null on a short sha256', () {
      final data = <String, dynamic>{
        'version': '0.2.0',
        'storagePath': 'firmware/prod/v0.2.0/petrom.zip',
        'sha256': 'tooShort',
        'publishedAt': '2026-05-17T00:00:00.000Z',
      };
      expect(
        FirmwareRelease.fromManifest(data, channel: FirmwareChannel.prod),
        isNull,
      );
    });

    test('returns null on a missing version', () {
      final data = <String, dynamic>{
        'storagePath': 'firmware/prod/v0.2.0/petrom.zip',
        'sha256': 'a' * 64,
        'publishedAt': '2026-05-17T00:00:00.000Z',
      };
      expect(
        FirmwareRelease.fromManifest(data, channel: FirmwareChannel.prod),
        isNull,
      );
    });

    test('dev metadata round-trips', () {
      final data = <String, dynamic>{
        'version': '0.2.0-dev-20260517-abc1234',
        'storagePath': 'firmware/dev/0.2.0-dev-20260517-abc1234/petrom.zip',
        'sha256': 'b' * 64,
        'publishedAt': '2026-05-17T00:00:00.000Z',
        'gitSha': 'abc1234',
        'builtBy': 'engineer@example.com',
        'expiresAt': '2026-06-17T00:00:00.000Z',
      };
      final r = FirmwareRelease.fromManifest(
        data,
        channel: FirmwareChannel.dev,
      );
      expect(r, isNotNull);
      expect(r!.gitSha, 'abc1234');
      expect(r.builtBy, 'engineer@example.com');
      expect(r.expiresAt, isNotNull);
    });
  });
}
