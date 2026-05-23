import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';
import 'package:smart_pet_tag/screens/firmware_update_screen.dart';

/// Pins the semver-aware "should we offer this manifest?" logic added for
/// #80. The prod channel must refuse downgrades and same-version reinstalls
/// (a misedited Firestore manifest could otherwise ship a regression to
/// every field tag); the dev channel keeps plain string inequality so
/// engineers can roll test images backwards and install arbitrarily-tagged
/// builds.
void main() {
  group('FirmwareUpdateScreen.isManifestNewer — prod channel', () {
    test('strict semver-greater accepted', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.0.0',
          manifestVersion: '3.1.0',
          channel: FirmwareChannel.prod,
        ),
        isTrue,
      );
    });

    test('strict semver-greater across major boundary accepted', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.9.9',
          manifestVersion: '4.0.0',
          channel: FirmwareChannel.prod,
        ),
        isTrue,
      );
    });

    test('downgrade rejected — the #80 guard', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.1.0',
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.prod,
        ),
        isFalse,
        reason:
            'A misedited manifest must not be allowed to downgrade field tags.',
      );
    });

    test('same-version reinstall rejected', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.0.0',
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.prod,
        ),
        isFalse,
      );
    });

    test('patch-level newer accepted', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.0.0',
          manifestVersion: '3.0.1',
          channel: FirmwareChannel.prod,
        ),
        isTrue,
      );
    });

    test(
      'malformed current version falls back to inequality (surfaces visibly)',
      () {
        expect(
          FirmwareUpdateScreen.isManifestNewer(
            current: 'not-a-version',
            manifestVersion: '3.1.0',
            channel: FirmwareChannel.prod,
          ),
          isTrue,
          reason:
              'Fall-back to string inequality keeps the offer visible so a '
              'malformed manifest is noticed, not silently hidden.',
        );
      },
    );

    test('malformed manifest version falls back to inequality', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.0.0',
          manifestVersion: 'broken',
          channel: FirmwareChannel.prod,
        ),
        isTrue,
      );
    });
  });

  group('FirmwareUpdateScreen.isManifestNewer — dev channel', () {
    test('any inequality is installable (rollback allowed)', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.1.0',
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.dev,
        ),
        isTrue,
        reason:
            'Dev channel allows downgrade installs for test images and '
            'rollback workflows.',
      );
    });

    test('same version is NOT offered', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.0.0',
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.dev,
        ),
        isFalse,
      );
    });

    test('arbitrary tag accepted', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: '3.0.0',
          manifestVersion: 'feature-foo',
          channel: FirmwareChannel.dev,
        ),
        isTrue,
      );
    });
  });

  group('FirmwareUpdateScreen.isManifestNewer — unknown current version', () {
    test('null current always offers manifest (prod)', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: null,
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.prod,
        ),
        isTrue,
      );
    });

    test("literal 'unknown' current always offers manifest (prod)", () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: 'unknown',
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.prod,
        ),
        isTrue,
      );
    });

    test('null current always offers manifest (dev)', () {
      expect(
        FirmwareUpdateScreen.isManifestNewer(
          current: null,
          manifestVersion: '3.0.0',
          channel: FirmwareChannel.dev,
        ),
        isTrue,
      );
    });
  });
}
