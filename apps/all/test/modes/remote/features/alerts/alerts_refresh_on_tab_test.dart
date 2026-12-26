// The Active Alarms tab is permanent, so loading only in initState let it
// keep claiming an all-clear while a critical alarm was firing. Re-selecting
// the tab must re-read without a pull-to-refresh.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/alerts/alerts_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/components.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

String _rawNow() {
  final n = DateTime.now().toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)} '
      '${two(n.hour)}:${two(n.minute)}:${two(n.second)}';
}

Map<String, dynamic> _critical() => {
      'id': 'alert-1',
      'deviceId': 'gw-1',
      'deviceName': 'Garage pack',
      'severity': 'critical',
      'message': 'Cell 2 is overvoltage',
      'createdAt': _rawNow(),
      'createdAtLabel': 'Just now',
      'isResolved': false,
    };

void main() {
  testWidgets('re-selecting the Active tab shows an alarm raised after opening',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    var alertCalls = 0;
    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/dashboard/alerts')) {
          alertCalls++;
          return _json({
            'alerts': alertCalls == 1 ? <dynamic>[] : [_critical()],
            'hasMore': false,
          }, 200);
        }
        if (path.endsWith('/dashboard/devices')) {
          return _json({'devices': <dynamic>[]}, 200);
        }
        return _json({}, 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
      home: const AlertsScreen(),
    ));
    await tester.pumpAndSettle();

    expect(
      find.text('All battery systems are operating within normal parameters.'),
      findsOneWidget,
    );

    // Re-select the already-active tab: no pull-to-refresh, no navigation.
    await tester.tap(find.descendant(
      of: find.byType(JKBMSRTabs),
      matching: find.text('Active Alarms'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Cell 2 is overvoltage'), findsOneWidget);
    expect(
      find.text('All battery systems are operating within normal parameters.'),
      findsNothing,
    );

    await tester.pump(const Duration(seconds: 6));
  });
}
