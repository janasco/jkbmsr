// The home Alert Summary is built from alert timestamps. The alerts endpoint
// used to send createdAt as the human string "5 min ago", which the app's
// parser could not turn into a time, so the summary read "No alerts in this
// period" with 0/0/0 during live critical alarms.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/devices/device_list_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _device() => {
      'id': 'gw-1',
      'name': 'Garage pack',
      'status': 'online',
      'targetHardware': 'esp32-s3-16mb',
      'otaChannel': 'stable',
      'soc': 84,
      'voltage': 53.2,
      'current': -12.0,
      'lastSeen': '2026-11-09 10:00:00',
      'updateAvailable': false,
      'expectedIntervalSeconds': 60,
      'secondsSinceLastTelemetry': 12,
      'isOwner': true,
    };

String _rawNow() {
  final n = DateTime.now().toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)} '
      '${two(n.hour)}:${two(n.minute)}:${two(n.second)}';
}

Map<String, dynamic> _alert(String id, String severity, String createdAt) => {
      'id': id,
      'deviceId': 'gw-1',
      'deviceName': 'Garage pack',
      'severity': severity,
      'message': 'Alarm $id',
      'createdAt': createdAt,
      'isResolved': false,
    };

Future<void> _pumpWithAlertFixture(
  WidgetTester tester,
  List<Map<String, dynamic>> alerts,
) async {
  tester.view.physicalSize = const Size(500, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  APIClient.configure(
    baseUrl: 'https://test.local',
    client: MockClient((request) async {
      final path = request.url.path;
      if (path == '/v1/dashboard/alerts') {
        return _json({'alerts': alerts, 'hasMore': false}, 200);
      }
      if (path == '/v1/dashboard/devices') {
        return _json({
          'devices': [_device()]
        }, 200);
      }
      if (path == '/v1/dashboard/devices/gw-1/telemetry/history') {
        return _json({'points': <dynamic>[]}, 200);
      }
      if (path == '/v1/dashboard/devices/gw-1/config') {
        return _json({'config': <String, dynamic>{}}, 200);
      }
      return _json({'error': 'not found'}, 404);
    }),
  );

  await tester.pumpWidget(MaterialApp(
    theme: JKBMSRTheme.darkTheme,
    home: const DeviceListScreen(),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('two current alerts are counted in the Alert Summary',
      (tester) async {
    await _pumpWithAlertFixture(tester, [
      _alert('a1', 'critical', _rawNow()),
      _alert('a2', 'warning', _rawNow()),
    ]);

    expect(find.text('No alerts in this period.'), findsNothing);
    // Critical 1 (50%) and Warning 1 (50%), with Resolved 0.
    expect(find.text('1 (50%)'), findsNWidgets(2));
    expect(find.text('0 (0%)'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a legacy relative createdAt still yields a usable time',
      (tester) async {
    // Cached payloads written before the API contract change carried prose.
    await _pumpWithAlertFixture(tester, [
      _alert('a1', 'critical', '5 min ago'),
      _alert('a2', 'warning', '2 min ago'),
    ]);

    expect(find.text('No alerts in this period.'), findsNothing);
    expect(find.text('1 (50%)'), findsNWidgets(2));

    await tester.pump(const Duration(seconds: 6));
  });
}
