import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:universal_ble/universal_ble.dart';

import '../support/fake_universal_ble.dart';

/// A platform that records the order of the radio calls the service makes, so
/// "disconnect the old pack before connecting the new one" is observable.
final class _RecordingPlatform extends FakeUniversalBlePlatform {
  final List<String> calls = <String>[];

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    calls.add('connect:$deviceId');
    updateConnection(deviceId, true);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    calls.add('disconnect:$deviceId');
    updateConnection(deviceId, false);
  }
}

void main() {
  late _RecordingPlatform fake;
  final service = BleBmsService();

  setUp(() async {
    fake = _RecordingPlatform();
    UniversalBle.setInstance(fake);
    service.debugRadioEnabled = false;
    service.debugResetConnectionState();
    await service.disconnect();
    fake.calls.clear();
  });

  tearDown(() async {
    service.debugResetConnectionState();
    await service.disconnect();
    fake.calls.clear();
  });

  // FIX 1: with no listener on UniversalBle.connectionStream, a pack that
  // sleeps or leaves range keeps _connectedDeviceId set, so isConnected stays
  // true and the dashboard keeps painting the last readings as live forever.
  // Pre-fix this fails: isConnected remains true and the status still reads
  // "BMS Not Connected" rather than the disconnected reset.
  test('a remote connection loss clears the link, live data and status',
      () async {
    const id = 'AA:BB:CC:DD:EE:01';
    expect(await service.connectDevice(id), isTrue);
    expect(service.isConnected, isTrue);

    // The peripheral closed the link (sleep, range, Bluetooth off).
    fake.updateConnection(id, false);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(service.isConnected, isFalse,
        reason: 'a remote disconnect must clear the connected device id');
    expect(service.hasLiveData, isFalse,
        reason: 'stale readings must stop being presented as live');
    expect(service.currentStatus.modelName, 'BMS Disconnected',
        reason: 'the status must be reset, not left on the last reading');
  });

  // FIX 3: connectDevice overwrote the connected id without closing the
  // previous GATT link, so switching packs leaked a connection.
  // Pre-fix this fails with ['connect:a', 'connect:b'] and no disconnect.
  test('connecting to a different pack disconnects the previous one first',
      () async {
    const a = 'AA:BB:CC:DD:EE:02';
    const b = 'AA:BB:CC:DD:EE:03';

    expect(await service.connectDevice(a), isTrue);
    expect(await service.connectDevice(b), isTrue);

    expect(fake.calls, ['connect:$a', 'disconnect:$a', 'connect:$b']);
  });
}
