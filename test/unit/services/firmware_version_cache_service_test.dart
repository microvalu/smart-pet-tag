import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_pet_tag/services/firmware_version_cache_service.dart';

void main() {
  late FirmwareVersionCacheService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = FirmwareVersionCacheService(
      prefs: await SharedPreferences.getInstance(),
    );
  });

  test('getVersion returns null for unseen tag', () async {
    expect(await service.getVersion('AA:BB:CC:DD:EE:FF'), isNull);
  });

  test('recordVersion + getVersion round-trip', () async {
    await service.recordVersion('AA:BB:CC:DD:EE:FF', '3.0.0');
    expect(await service.getVersion('AA:BB:CC:DD:EE:FF'), '3.0.0');
  });

  test('recordVersion overwrites previous entry', () async {
    await service.recordVersion('AA:BB:CC:DD:EE:FF', '3.0.0');
    await service.recordVersion('AA:BB:CC:DD:EE:FF', '3.1.0');
    expect(await service.getVersion('AA:BB:CC:DD:EE:FF'), '3.1.0');
  });

  test('getAll surfaces every recorded tag', () async {
    await service.recordVersion('AA:BB:CC:DD:EE:01', '3.0.0');
    await service.recordVersion('AA:BB:CC:DD:EE:02', '3.1.0');
    final all = await service.getAll();
    expect(all, {'AA:BB:CC:DD:EE:01': '3.0.0', 'AA:BB:CC:DD:EE:02': '3.1.0'});
  });

  test('clear removes a single tag without touching others', () async {
    await service.recordVersion('AA:BB:CC:DD:EE:01', '3.0.0');
    await service.recordVersion('AA:BB:CC:DD:EE:02', '3.1.0');
    await service.clear('AA:BB:CC:DD:EE:01');
    expect(await service.getVersion('AA:BB:CC:DD:EE:01'), isNull);
    expect(await service.getVersion('AA:BB:CC:DD:EE:02'), '3.1.0');
  });

  test('persists across instances backed by the same prefs', () async {
    await service.recordVersion('AA:BB:CC:DD:EE:FF', '3.0.0');
    final fresh = FirmwareVersionCacheService(
      prefs: await SharedPreferences.getInstance(),
    );
    expect(await fresh.getVersion('AA:BB:CC:DD:EE:FF'), '3.0.0');
  });

  test('versions containing spaces survive round-trip', () async {
    // The on-disk format uses a single space as the key/value separator; if
    // a version string ever contains a space (release-notes-bearing dev
    // builds did, briefly), only the first space should split.
    await service.recordVersion('AA:BB:CC:DD:EE:FF', '3.0.0-dev with space');
    expect(
      await service.getVersion('AA:BB:CC:DD:EE:FF'),
      '3.0.0-dev with space',
    );
  });
}
