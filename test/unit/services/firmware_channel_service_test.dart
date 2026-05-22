import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';

void main() {
  late FirmwareChannelService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = FirmwareChannelService(
      prefs: await SharedPreferences.getInstance(),
    );
  });

  group('FirmwareChannelService - channel selection', () {
    test('defaults to prod when no value persisted', () async {
      expect(await service.currentChannel(), FirmwareChannel.prod);
    });

    test('persists and reads back the selected channel', () async {
      await service.setChannel(FirmwareChannel.dev);
      expect(await service.currentChannel(), FirmwareChannel.dev);

      await service.setChannel(FirmwareChannel.prod);
      expect(await service.currentChannel(), FirmwareChannel.prod);
    });

    test('fromWire falls back to prod on unknown values', () {
      expect(FirmwareChannel.fromWire('garbage'), FirmwareChannel.prod);
      expect(FirmwareChannel.fromWire(null), FirmwareChannel.prod);
    });
  });

  group('FirmwareChannelService - dev unlock', () {
    test('isDevToggleVisible is false by default on prod flavor', () async {
      // AppEnv.current is `prod` under `flutter test` (no APP_ENV define
      // set) and DEV_CHANNEL is not defined, so the toggle stays hidden
      // until the user does the 7-tap unlock. This is the exact
      // invariant prod-flavor users see — no engineering surfaces on a
      // fresh install.
      expect(await service.isDevToggleVisible(), isFalse);
    });

    test(
      'isDevToggleVisible flips to true after 7 taps, stays true after relock+re-tap',
      () async {
        for (var i = 0; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
          await service.registerVersionTap();
        }
        expect(await service.isDevToggleVisible(), isTrue);

        await service.relockDevToggle();
        expect(await service.isDevToggleVisible(), isFalse);

        for (var i = 0; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
          await service.registerVersionTap();
        }
        expect(await service.isDevToggleVisible(), isTrue);
      },
    );

    test('release-flavor path: hidden until tap threshold reached', () async {
      for (var i = 1; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
        expect(await service.registerVersionTap(), isFalse);
      }
      expect(await service.registerVersionTap(), isTrue);
    });

    test(
      'subsequent threshold-reaching taps return false (idempotent)',
      () async {
        for (var i = 0; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
          await service.registerVersionTap();
        }
        for (var i = 0; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
          expect(await service.registerVersionTap(), isFalse);
        }
      },
    );

    test('relockDevToggle clears persistence and resets channel', () async {
      await service.setChannel(FirmwareChannel.dev);
      for (var i = 0; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
        await service.registerVersionTap();
      }

      await service.relockDevToggle();

      expect(await service.currentChannel(), FirmwareChannel.prod);
      // After relock, must take a full threshold of taps again to unlock.
      for (var i = 1; i < FirmwareChannelConfig.devUnlockTapCount; i++) {
        expect(await service.registerVersionTap(), isFalse);
      }
      expect(await service.registerVersionTap(), isTrue);
    });
  });
}
