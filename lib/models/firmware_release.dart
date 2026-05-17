import 'package:smart_pet_tag/config/firmware_channel.dart';

/// One published firmware release, parsed from a Firestore manifest doc.
///
/// Manifest doc shape (both `firmware/prod` and `firmware/dev`):
/// ```
/// {
///   version:       String   // e.g. "0.2.0" or "0.2.0-dev-20260517-abc1234"
///   minVersion:    String?  // optional client gate; older app builds refuse
///   releaseNotes:  String?
///   storagePath:   String   // gs:// path or bucket-relative path
///   sha256:        String   // hex, lowercase
///   publishedAt:   Timestamp
///   gitSha:        String?  // dev only
///   builtBy:       String?  // dev only
///   expiresAt:     Timestamp? // dev only — UI shows staleness warning past
///                              // this time
/// }
/// ```
class FirmwareRelease {
  const FirmwareRelease({
    required this.channel,
    required this.version,
    required this.storagePath,
    required this.sha256,
    required this.publishedAt,
    this.minVersion,
    this.releaseNotes,
    this.gitSha,
    this.builtBy,
    this.expiresAt,
  });

  final FirmwareChannel channel;
  final String version;
  final String? minVersion;
  final String? releaseNotes;
  final String storagePath;

  /// Hex-encoded sha256 of the `.zip`, lowercase.
  final String sha256;

  final DateTime publishedAt;

  // Dev-channel-only metadata.
  final String? gitSha;
  final String? builtBy;
  final DateTime? expiresAt;

  /// Parse from a Firestore document `data()` map. Returns `null` if
  /// required fields are missing or malformed.
  static FirmwareRelease? fromManifest(
    Map<String, dynamic> data, {
    required FirmwareChannel channel,
  }) {
    final version = data['version'];
    final storagePath = data['storagePath'];
    final sha256 = data['sha256'];
    final publishedAt = _readDate(data['publishedAt']);
    if (version is! String || version.isEmpty) return null;
    if (storagePath is! String || storagePath.isEmpty) return null;
    if (sha256 is! String || sha256.length != 64) return null;
    if (publishedAt == null) return null;

    return FirmwareRelease(
      channel: channel,
      version: version,
      minVersion: data['minVersion'] as String?,
      releaseNotes: data['releaseNotes'] as String?,
      storagePath: storagePath,
      sha256: sha256.toLowerCase(),
      publishedAt: publishedAt,
      gitSha: data['gitSha'] as String?,
      builtBy: data['builtBy'] as String?,
      expiresAt: _readDate(data['expiresAt']),
    );
  }

  bool get isExpired {
    final exp = expiresAt;
    return exp != null && DateTime.now().isAfter(exp);
  }

  /// Convert back to a manifest map (used by the publish script and tests).
  Map<String, dynamic> toManifest() => {
    'version': version,
    if (minVersion != null) 'minVersion': minVersion,
    if (releaseNotes != null) 'releaseNotes': releaseNotes,
    'storagePath': storagePath,
    'sha256': sha256,
    'publishedAt': publishedAt.toUtc().toIso8601String(),
    if (gitSha != null) 'gitSha': gitSha,
    if (builtBy != null) 'builtBy': builtBy,
    if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
  };

  static DateTime? _readDate(Object? raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    // Firestore Timestamp duck-typed via toDate()
    try {
      final dyn = raw as dynamic;
      final dt = dyn.toDate();
      if (dt is DateTime) return dt;
    } catch (_) {
      // fall through
    }
    return null;
  }
}
