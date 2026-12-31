// The Account settings screen carries an optional email-updates preference.
// These tests pin that it loads the server's value (both true and false),
// sends the exact PUT body on toggle, reverts on failure with a plain message,
// and makes no write call unless the user actually toggles it.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/settings/settings_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

const _switchKey = ValueKey('email-updates-switch');

class _Harness {
  final List<http.Request> requests = [];
  bool serverConsent;
  bool failPut;

  _Harness({this.serverConsent = false, this.failPut = false});

  Iterable<http.Request> get consentPuts => requests.where(
      (r) => r.method == 'PUT' && r.url.path == '/v1/user/marketing-consent');

  MockClient get client => MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        if (path == '/v1/dashboard/devices') {
          return _json({
            'devices': [
              {
                'id': 'gw-1',
                'name': 'Home Battery',
                'status': 'online',
                'targetHardware': 'esp32dev',
                'otaChannel': 'stable',
                'soc': 80,
                'voltage': 52.1,
                'current': 1.2,
                'firmwareVersion': '1.2.3',
                'lastSeen': '2026-10-09 10:00:00',
                'updateAvailable': false,
                'isOwner': true,
              }
            ],
          }, 200);
        }
        if (path == '/v1/dashboard/devices/gw-1/config') {
          return _json({'config': <String, dynamic>{}}, 200);
        }
        if (path == '/v1/user/sessions') {
          return _json({'sessions': <dynamic>[]}, 200);
        }
        if (path == '/v1/user/me' && request.method == 'GET') {
          return _json({
            'user': {
              'id': 'user-1',
              'email': 'owner@example.com',
              'marketingConsent': serverConsent,
            },
          }, 200);
        }
        if (path == '/v1/user/marketing-consent' && request.method == 'PUT') {
          if (failPut) {
            return _json({'error': 'Could not save your preference'}, 500);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          serverConsent = body['marketingConsent'] == true;
          return _json({'ok': true, 'marketingConsent': serverConsent}, 200);
        }
        return _json({'error': 'not found'}, 404);
      });
}

Future<_Harness> _pumpSettings(
  WidgetTester tester, {
  bool serverConsent = false,
  bool failPut = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  const packageChannel =
      MethodChannel('dev.fluttercommunity.plus/package_info');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(packageChannel, (call) async {
    if (call.method == 'getAll') {
      return <String, dynamic>{
        'appName': 'JK BMS Remote',
        'packageName': 'com.jkbmsr.app',
        'version': '1.0.1',
        'buildNumber': '2',
        'buildSignature': '',
      };
    }
    return null;
  });

  final harness = _Harness(serverConsent: serverConsent, failPut: failPut);
  APIClient.configure(baseUrl: 'https://test.local', client: harness.client);

  tester.view.physicalSize = const Size(400, 2800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    theme: JKBMSRTheme.darkTheme,
    home: SettingsScreen(externalLinkLauncher: (_) async => true),
  ));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Account'));
  await tester.pumpAndSettle();
  return harness;
}

SwitchListTile _emailSwitch(WidgetTester tester) =>
    tester.widget<SwitchListTile>(find.byKey(_switchKey));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('loads the current preference when it is on', (tester) async {
    final harness = await _pumpSettings(tester, serverConsent: true);

    expect(_emailSwitch(tester).value, isTrue);
    expect(find.text('Send me email updates'), findsOneWidget);
    expect(harness.consentPuts, isEmpty);

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('loads the current preference when it is off, with no write call',
      (tester) async {
    final harness = await _pumpSettings(tester, serverConsent: false);

    expect(_emailSwitch(tester).value, isFalse);
    expect(find.text('Send me email updates'), findsOneWidget);
    expect(find.textContaining('Off by default'), findsOneWidget);
    expect(harness.consentPuts, isEmpty);
    expect(
      harness.requests.where((r) => r.url.path == '/v1/user/marketing-consent'),
      isEmpty,
    );

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('toggling on sends {"marketingConsent":true} and updates state',
      (tester) async {
    final harness = await _pumpSettings(tester, serverConsent: false);

    await tester.tap(find.byKey(_switchKey));
    await tester.pumpAndSettle();

    expect(harness.consentPuts, hasLength(1));
    final put = harness.consentPuts.single;
    expect(jsonDecode(put.body), {'marketingConsent': true});
    expect(_emailSwitch(tester).value, isTrue);

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('toggling off sends {"marketingConsent":false} and updates state',
      (tester) async {
    final harness = await _pumpSettings(tester, serverConsent: true);
    expect(_emailSwitch(tester).value, isTrue);

    await tester.tap(find.byKey(_switchKey));
    await tester.pumpAndSettle();

    expect(harness.consentPuts, hasLength(1));
    expect(jsonDecode(harness.consentPuts.single.body),
        {'marketingConsent': false});
    expect(_emailSwitch(tester).value, isFalse);

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a failed save reverts the switch and shows a plain message',
      (tester) async {
    final harness = await _pumpSettings(
      tester,
      serverConsent: false,
      failPut: true,
    );

    await tester.tap(find.byKey(_switchKey));
    await tester.pumpAndSettle();

    expect(harness.consentPuts, hasLength(1));
    expect(_emailSwitch(tester).value, isFalse);
    expect(
      find.textContaining('Could not update email updates'),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 6));
  });
}
