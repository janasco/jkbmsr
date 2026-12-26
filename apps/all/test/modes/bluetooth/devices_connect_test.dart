import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/bluetooth/screens/devices_screen.dart';
import 'package:jkbmsr_app/modes/bluetooth/services/ble_service.dart';
import 'package:universal_ble/universal_ble.dart';

import 'support/fake_universal_ble.dart';

/// Finds one JK-BMS during the scan, then holds the connect attempt open for a
/// moment before failing with a reason, like a real timeout does.
final class _FailingConnectPlatform extends FakeUniversalBlePlatform {
  int connectCalls = 0;

  @override
  Future<void> startScan(
      {ScanFilter? scanFilter, PlatformConfig? platformConfig}) async {
    updateScanResult(BleDevice(
      deviceId: 'AA:BB:CC:DD:EE:04',
      name: 'JK-BMS',
      rssi: -48,
      services: const ['0000ffe0-0000-1000-8000-00805f9b34fb'],
    ));
  }

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    connectCalls++;
    // Runs on the test's fake clock, so the two taps land while this is still
    // in flight and the failure arrives when the clock is advanced.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    throw Exception('The connection timed out. Move closer to the battery.');
  }
}

Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: child),
    );

void main() {
  final service = BleBmsService();
  late _FailingConnectPlatform fake;

  setUp(() {
    fake = _FailingConnectPlatform();
    UniversalBle.setInstance(fake);
    service.debugResetScanningState();
    service.debugResetConnectionState();
    service.debugRadioEnabled = true;
    service.debugScanWindow = const Duration(milliseconds: 50);
  });

  tearDown(() {
    service.debugResetScanningState();
    service.debugResetConnectionState();
  });

  // FIX 2: a failed connect returned false and the caller only navigated on
  // true, so a timeout left the same screen with no reason, and a second tap
  // started a concurrent connect. Pre-fix: no "Could not connect" card exists
  // and connectCalls is 2 after the double tap.
  testWidgets('a failed connect shows its reason and ignores a double tap',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrap(DevicesScreen(onConnected: () {})));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('JK-BMS'), findsOneWidget,
        reason: 'the scan should have produced the fake device');

    final connect = find.byTooltip('Connect');
    expect(connect, findsOneWidget);

    // Two taps before the first attempt can finish. The second must be
    // swallowed by the in-flight state, not open a second connection.
    await tester.tap(connect);
    await tester.tap(connect);
    expect(fake.connectCalls, 1,
        reason: 'a second tap while connecting must be ignored');

    // The row itself shows the attempt is in flight.
    await tester.pump();
    expect(find.byTooltip('Connecting'), findsOneWidget,
        reason: 'the row must mark the in-flight connection');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The attempt now fails with the platform's reason.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Could not connect'), findsOneWidget,
        reason: 'a failed connect must be explained on the screen');
    expect(find.textContaining('timed out'), findsOneWidget,
        reason: 'the platform reason must reach the owner, not just the log');
    expect(fake.connectCalls, 1);
  });
}
