// Unit tests for the optional email-updates preference client methods. The
// HTTP layer is mocked at the http.Client seam, so nothing touches the network.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/services/api_client.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('getMarketingConsent', () {
    test('GETs /v1/user/me and reads user.marketingConsent', () async {
      late http.Request captured;
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient((request) async {
          captured = request;
          return _json({
            'user': {'id': 'user-1', 'marketingConsent': true},
          }, 200);
        }),
      );

      final value = await APIClient().getMarketingConsent();

      expect(captured.method, 'GET');
      expect(captured.url.path, '/v1/user/me');
      expect(value, isTrue);
    });

    test('treats a missing marketingConsent field as off', () async {
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient((request) async => _json({
              'user': {'id': 'user-1'},
            }, 200)),
      );

      expect(await APIClient().getMarketingConsent(), isFalse);
    });

    test('surfaces a server error', () async {
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient(
          (request) async => _json({'error': 'Unauthorized'}, 403),
        ),
      );

      await expectLater(
        APIClient().getMarketingConsent(),
        throwsA(predicate((e) => e.toString().contains('Unauthorized'))),
      );
    });
  });

  group('setMarketingConsent', () {
    test('PUTs the exact JSON body and returns the confirmed value', () async {
      late http.Request captured;
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient((request) async {
          captured = request;
          return _json({'ok': true, 'marketingConsent': true}, 200);
        }),
      );

      final confirmed = await APIClient().setMarketingConsent(true);

      expect(captured.method, 'PUT');
      expect(captured.url.path, '/v1/user/marketing-consent');
      expect(jsonDecode(captured.body), {'marketingConsent': true});
      expect(confirmed, isTrue);
    });

    test('sends false when opting out', () async {
      late http.Request captured;
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient((request) async {
          captured = request;
          return _json({'ok': true, 'marketingConsent': false}, 200);
        }),
      );

      final confirmed = await APIClient().setMarketingConsent(false);

      expect(jsonDecode(captured.body), {'marketingConsent': false});
      expect(confirmed, isFalse);
    });

    test('does not claim success without a confirmed boolean', () async {
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient((request) async => _json({'ok': true}, 200)),
      );

      await expectLater(
        APIClient().setMarketingConsent(true),
        throwsA(predicate(
          (e) => e.toString().contains('did not confirm'),
        )),
      );
    });

    test('surfaces the server error message', () async {
      APIClient.configure(
        baseUrl: 'https://test.local',
        client: MockClient(
          (request) async => _json({'error': 'Could not save'}, 500),
        ),
      );

      await expectLater(
        APIClient().setMarketingConsent(true),
        throwsA(predicate((e) => e.toString().contains('Could not save'))),
      );
    });
  });
}
