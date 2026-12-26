// "Update Now" used to queue the same request as "Check Update" and then say
// the gateway would install it, without ever reading the command it queued.
// A failed install therefore looked identical to a queued one. This test
// drives the command through a pending then failed state and requires the
// screen to report the failure.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/ota/ota_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a queued update that ends failed is reported as a failure',
      (tester) async {
    tester.view.physicalSize = const Size(600, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    var commandCalls = 0;

    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/ota/check')) {
          return _json({'requestId': 'req-1', 'status': 'pending'}, 202);
        }
        if (path.endsWith('/ota/command')) {
          commandCalls++;
          if (commandCalls == 1) {
            return _json({
              'command': {
                'requestId': 'req-1',
                'status': 'pending',
                'message': '',
              }
            }, 200);
          }
          return _json({
            'command': {
              'requestId': 'req-1',
              'status': 'failed',
              'message': 'signature mismatch',
            }
          }, 200);
        }
        if (path.endsWith('/ota/history')) {
          return _json({'events': <dynamic>[]}, 200);
        }
        if (path.endsWith('/config')) {
          return _json({
            'config': {
              'firmwareVersion': '0.9.1',
              'latestFirmwareVersion': '0.9.2',
              'updateAvailable': true,
            }
          }, 200);
        }
        if (path.endsWith('/dashboard/devices')) {
          return _json({'devices': <dynamic>[]}, 200);
        }
        return _json({'error': 'not found'}, 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
      home: const OTAScreen(deviceId: 'gw-1'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Update Now'), findsOneWidget);
    await tester.tap(find.text('Update Now'));
    await tester.pumpAndSettle();

    expect(find.text('Check for firmware update'), findsOneWidget);
    await tester.tap(find.text('Check now'));
    // The first command read is immediate; a pending answer schedules the
    // next poll three seconds later on the fake clock.
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(commandCalls, greaterThanOrEqualTo(2));
    expect(find.textContaining('Firmware update failed'), findsOneWidget);
    expect(
      find.textContaining('will install it if one is available'),
      findsNothing,
    );

    await tester.pump(const Duration(seconds: 6));
  });
}
