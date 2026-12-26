// A device row carries lastSeenAt, but Cells discarded it and the dashboard
// rendered the server's "Last update: 5 min ago" prose forever. A silent poll
// failure therefore left a green Online badge over hours-old readings.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/battery/battery_dashboard_screen.dart';
import 'package:jkbmsr_app/modes/remote/features/battery/cell_voltages_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

String _threeHoursAgo() => DateTime.now()
    .toUtc()
    .subtract(const Duration(hours: 3, minutes: 5))
    .toIso8601String()
    .replaceFirst('T', ' ')
    .split('.')
    .first;

Map<String, dynamic> _device() => {
      'id': 'gw-1',
      'name': 'Garage pack',
      'status': 'online',
      'targetHardware': 'esp32-s3-16mb',
      'otaChannel': 'stable',
      'soc': 84,
      'voltage': 53.2,
      'current': -12.0,
      'lastSeen': '5 min ago',
      'lastSeenAt': _threeHoursAgo(),
      'updateAvailable': false,
      'expectedIntervalSeconds': 60,
      'secondsSinceLastTelemetry': 11100,
      'isOwner': false,
      'dashboardTemplateMobile': 'default',
    };

Map<String, dynamic> _telemetry() => {
      'voltage': 53.2,
      'current': -12.0,
      'power': 638.4,
      'soc': 84,
      'temperature1': 22.0,
      'temperature2': 22.4,
      'cells': const [
        {'cell': 1, 'voltage': 3.297},
        {'cell': 2, 'voltage': 3.292},
        {'cell': 3, 'voltage': 3.297},
      ],
      'bms': {'balancing': false},
      'diagnostics': <String, dynamic>{},
    };

void _stubApi() {
  APIClient.configure(
    baseUrl: 'https://test.local',
    client: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/config')) {
        return _json({
          'config': {
            'telemetryIntervalSeconds': 60,
            'batteryAnimationsEnabled': false,
          }
        }, 200);
      }
      if (path.endsWith('/ble/history')) {
        return _json({'events': <dynamic>[]}, 200);
      }
      if (path.endsWith('/telemetry/history')) {
        return _json({'points': <dynamic>[]}, 200);
      }
      if (path.contains('/dashboard/devices/')) {
        return _json({'device': _device(), 'telemetry': _telemetry()}, 200);
      }
      if (path.endsWith('/dashboard/devices')) {
        return _json({
          'devices': [_device()]
        }, 200);
      }
      return _json({}, 200);
    }),
  );
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Cells shows a stale notice and never Online for old data',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    _stubApi();

    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
      home: const CellVoltagesScreen(deviceId: 'gw-1'),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Readings are stale'), findsOneWidget);
    expect(find.textContaining('3 hr ago'), findsWidgets);
    expect(find.text('Online'), findsNothing);

    await _dispose(tester);
  });

  testWidgets('the dashboard drops Online and shows the locally computed age',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    _stubApi();

    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
      home: const BatteryDashboardScreen(deviceId: 'gw-1'),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Readings are stale'), findsOneWidget);
    expect(find.textContaining('3 hr ago'), findsWidgets);
    expect(find.text('Online'), findsNothing);

    await _dispose(tester);
  });
}
