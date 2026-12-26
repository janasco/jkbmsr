// The diagnostics log is a record, not a reassurance. It used to print
// "(PIN verified)" for every switch toggle even though the service never read
// the pin it was handed, so the log claimed a check that had not happened.
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/security_service.dart';
import 'package:universal_ble/universal_ble.dart';

import '../support/fake_universal_ble.dart';

final class _WriteRecordingPlatform extends FakeUniversalBlePlatform {
  int writes = 0;

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {
    writes++;
  }
}

void main() {
  final service = BleBmsService();
  late _WriteRecordingPlatform fake;

  setUp(() async {
    fake = _WriteRecordingPlatform();
    UniversalBle.setInstance(fake);
    service.debugRadioEnabled = false;
    service.debugResetConnectionState();
    await service.disconnect();
    SecurityService().debugPinReader = () async => '1234';
    service.debugStartJkFallbackPolling('AA:BB:CC:DD:EE:55');
    // The fallback poll sends its first request at start; this test is about
    // what a toggle adds on top of that.
    fake.writes = 0;
  });

  tearDown(() async {
    service.handleAppLifecycleState(AppLifecycleState.paused);
    service.debugResetConnectionState();
    SecurityService().debugPinReader = null;
    await service.disconnect();
  });

  test('a wrong pin never produces a "(PIN verified)" line', () async {
    final logs = <String>[];
    final subscription = service.logStream.listen(logs.add);
    addTearDown(subscription.cancel);

    final ok = await service.toggleSwitch('charge', true, '0000');
    await Future<void>.delayed(Duration.zero);

    expect(ok, isFalse,
        reason: 'a wrong PIN must abort the write before any bytes are sent');
    expect(fake.writes, 0, reason: 'nothing may reach the hardware');

    expect(
      logs.where((line) => line.contains('PIN verified')),
      isEmpty,
      reason: 'the diagnostics log must never claim a check that did not happen',
    );
  });
}
