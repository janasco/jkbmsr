// The fallback JK poll beeps the hardware on every request, so an app that
// keeps polling in the background is both noisy and pointless. These tests pin
// the lifecycle contract: pause stops the timer arm, resume asks for data
// again instead of waiting out the next interval.
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:universal_ble/universal_ble.dart';

import '../support/fake_universal_ble.dart';

final class _WriteRecordingPlatform extends FakeUniversalBlePlatform {
  final List<List<int>> writes = <List<int>>[];

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {
    writes.add(List<int>.of(value));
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
    fake.writes.clear();
  });

  tearDown(() async {
    service.handleAppLifecycleState(AppLifecycleState.paused);
    service.debugResetConnectionState();
    await service.disconnect();
    fake.writes.clear();
  });

  testWidgets(
      'backgrounding pauses the fallback poll and resuming requests a frame again',
      (tester) async {
    service.debugStartJkFallbackPolling('AA:BB:CC:DD:EE:44');
    await tester.pump();
    expect(fake.writes, isNotEmpty,
        reason: 'the fallback poll sends its first request immediately');
    fake.writes.clear();

    service.handleAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 9));

    expect(fake.writes, isEmpty,
        reason: 'nine seconds of background time must contain zero requests; '
            'every request makes the hardware beep');

    service.handleAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();

    expect(fake.writes, isNotEmpty,
        reason: 'coming back to the foreground must ask for a fresh frame');

    // Stop the loop this test restarted so it does not outlive the test.
    service.handleAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
  });
}
