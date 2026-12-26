// Resolve selected used to abort on the first failure: successful resolves
// stayed visible until a manual refresh, and the whole selection stayed
// checked, so a retry hit alerts that were already resolved. Each id must be
// independent.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/alerts/alerts_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _active(String id, String message) => {
      'id': id,
      'deviceId': 'gw-1',
      'deviceName': 'Home Battery',
      'severity': 'warning',
      'message': message,
      'createdAt': '2026-09-01 10:00',
      'isResolved': false,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'resolves independently, reloads, and keeps only failures checked',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    var active = [
      _active('a1', 'Over-voltage a1'),
      _active('a2', 'Under-voltage a2'),
    ];

    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST' && path.endsWith('/alerts/a1/resolve')) {
          active = active.where((a) => a['id'] != 'a1').toList();
          return _json({'resolvedAt': '2026-09-01 11:00'}, 200);
        }
        if (request.method == 'POST' && path.endsWith('/alerts/a2/resolve')) {
          return _json({'error': 'Could not resolve alert'}, 500);
        }
        if (path.endsWith('/dashboard/alerts')) {
          return _json({'alerts': active, 'hasMore': false}, 200);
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

    expect(find.text('Over-voltage a1'), findsOneWidget);
    expect(find.text('Under-voltage a2'), findsOneWidget);

    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();

    expect(find.byType(Checkbox), findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).at(0));
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();

    expect(find.text('Resolve selected (2)'), findsOneWidget);
    await tester.tap(find.text('Resolve selected (2)'));
    await tester.pumpAndSettle();

    // a1 was resolved on the server, so the reload removed it. a2 failed and
    // stays visible with its checkbox still selected for a retry.
    expect(find.text('Over-voltage a1'), findsNothing);
    expect(find.text('Under-voltage a2'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(find.text('Resolve selected (1)'), findsOneWidget);
    expect(find.text('1 resolved, 1 failed.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
  });
}
