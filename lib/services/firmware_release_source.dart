import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';

/// Cloud surface for firmware releases. Two implementations:
///
/// - [FirebaseFirmwareReleaseSource] — production; reads Firestore + Storage.
/// - In-memory test doubles in `test/unit/services/firmware_release_service_test.dart`.
///
/// Abstracting the source keeps `FirmwareReleaseService` unit-testable
/// without dragging in `fake_cloud_firestore` / `firebase_storage_mocks`
/// dev deps.
abstract interface class FirmwareReleaseSource {
  /// Read and parse the manifest doc for the given channel. Returns `null`
  /// if the doc is missing or malformed.
  Future<FirmwareRelease?> readManifest(FirmwareChannel channel);

  /// Read the raw `.zip` bytes from the given storage path. The path comes
  /// from the manifest's `storagePath` field. Throws on network or
  /// authentication errors.
  Future<Uint8List> readBytes(String storagePath);
}

class FirebaseFirmwareReleaseSource implements FirmwareReleaseSource {
  FirebaseFirmwareReleaseSource({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _storage = storage ?? FirebaseStorage.instance;

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  @override
  Future<FirmwareRelease?> readManifest(FirmwareChannel channel) async {
    final path = switch (channel) {
      FirmwareChannel.prod => FirmwareChannelConfig.prodManifestPath,
      FirmwareChannel.dev => FirmwareChannelConfig.devManifestPath,
    };
    final snap = await _firestore.doc(path).get();
    final data = snap.data();
    if (data == null) return null;
    return FirmwareRelease.fromManifest(data, channel: channel);
  }

  @override
  Future<Uint8List> readBytes(String storagePath) async {
    // Strip a `gs://<bucket>/` prefix if present and treat the rest as
    // bucket-relative. Otherwise pass through.
    final ref = storagePath.startsWith('gs://')
        ? _storage.refFromURL(storagePath)
        : _storage.ref(storagePath);
    // 50 MB ceiling; current images are ~150 KB but the bootloader-side
    // limit is the real ceiling.
    const maxBytes = 50 * 1024 * 1024;
    final bytes = await ref.getData(maxBytes);
    if (bytes == null) {
      throw StateError('Storage returned no bytes for $storagePath');
    }
    return bytes;
  }
}
