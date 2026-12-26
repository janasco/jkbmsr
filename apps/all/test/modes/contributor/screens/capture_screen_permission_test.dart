import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkbmsr_app/modes/contributor/models/contribution.dart';
import 'package:jkbmsr_app/modes/contributor/screens/capture_screen.dart';
import 'package:jkbmsr_app/modes/contributor/services/ble_transport.dart';
import 'package:jkbmsr_app/modes/contributor/services/capture_service.dart';

/// A permanent permission denial cannot be fixed by "Try again": the only route
/// is the OS app-settings page. The opener is injected so the action can be
/// proved without the platform plugin.
void main() {
  testWidgets('a denied permission offers Open settings, which opens the OS settings',
      (WidgetTester tester) async {
    final controller = _PermissionDeniedController();
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: CaptureScreen(
        controller: controller,
        openSettings: () async => opened++,
      ),
    ));

    await tester.tap(find.text('Scan for JK-BMS'));
    await tester.pumpAndSettle();

    expect(find.text('Open settings'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Open settings'));
    await tester.pump();
    expect(opened, 1, reason: 'the injected opener must be invoked');
  });
}

class _PermissionDeniedController implements CaptureController {
  @override
  Future<bool> isSupported() async => true;

  @override
  Stream<List<BleScanResult>> scan({Duration timeout = const Duration(seconds: 1)}) {
    final stream = StreamController<List<BleScanResult>>();
    scheduleMicrotask(() {
      stream.addError(PlatformException(
        code: 'startScan',
        message: 'Permission BLUETOOTH_SCAN required to scan devices',
      ));
      stream.close();
    });
    return stream.stream;
  }

  @override
  Future<CaptureOutcome> capture(
    BleScanResult device, {
    Duration duration = CaptureService.defaultDuration,
    Duration handshakeTimeout = CaptureService.defaultHandshakeTimeout,
    bool includeSerial = false,
    required AppProvenance app,
    bool Function()? isCancelled,
    void Function(CaptureProgress progress)? onProgress,
  }) async =>
      CaptureOutcome.failure('not used');
}
