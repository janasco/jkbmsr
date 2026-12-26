// A 401 is not the idle timeout. Before this test the handler cleared the
// token immediately and always said "signed out due to inactivity", even for
// an active user whose server-side JWT had simply expired; biometric unlock
// was only ever tried on the idle path.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/models/user.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/services/auth_store.dart';
import 'package:jkbmsr_app/modes/remote/services/session_expiry_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AuthStore.instance.clearUser();
    SessionExpiryHandler.relogin = () async => false;
    SessionExpiryHandler.showMessage =
        (String message, {required bool isError}) {};
  });

  tearDown(() {
    SessionExpiryHandler.relogin = () async => false;
    SessionExpiryHandler.showMessage =
        (String message, {required bool isError}) {};
  });

  test('a 401 tries biometric re-login and never claims inactivity', () async {
    await AuthStore.instance.saveUser(
      User(id: 'u1', email: 'user@example.com', token: 'expired-token'),
    );

    var attempted = false;
    final messages = <String>[];
    SessionExpiryHandler.relogin = () async {
      attempted = true;
      return true;
    };
    SessionExpiryHandler.showMessage =
        (String message, {required bool isError}) => messages.add(message);

    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((_) async => http.Response(
            jsonEncode({'error': 'Unauthorized'}),
            401,
            headers: {'content-type': 'application/json'},
          )),
    );

    await expectLater(
      APIClient.instance.getDevices(),
      throwsA(isA<SessionExpiredException>()),
    );
    // _handleResponse starts the handler without awaiting it.
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(attempted, isTrue,
        reason:
            'a 401 must try the same biometric quick-unlock as the idle path');
    expect(messages, isEmpty,
        reason: 'a successful biometric re-login must not sign the user out');
    expect(messages, isNot(contains(contains('inactivity'))));
    expect(await AuthStore.instance.hasToken(), isTrue,
        reason: 'the restored session must survive');
  });

  test('a failed re-login says the session expired, not inactivity', () async {
    await AuthStore.instance.saveUser(
      User(id: 'u1', email: 'user@example.com', token: 'expired-token'),
    );

    final messages = <String>[];
    SessionExpiryHandler.relogin = () async => false;
    SessionExpiryHandler.showMessage =
        (String message, {required bool isError}) => messages.add(message);

    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((_) async => http.Response(
            jsonEncode({'error': 'Unauthorized'}),
            401,
            headers: {'content-type': 'application/json'},
          )),
    );

    await expectLater(
      APIClient.instance.getDevices(),
      throwsA(isA<SessionExpiredException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(messages, hasLength(1));
    expect(messages.single, contains('session expired'));
    expect(messages.single, isNot(contains('inactivity')));
    expect(await AuthStore.instance.hasToken(), isFalse);
  });
}
