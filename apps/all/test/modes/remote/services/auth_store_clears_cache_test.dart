// Signing out must not leave the previous account's cached payloads behind.
// CacheService.clearCache() existed but had no call sites, so after switching
// accounts a failed fetch served the old account's gateways.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/services/auth_store.dart';
import 'package:jkbmsr_app/modes/remote/services/cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'clearUser removes cached API payloads so a failed fetch cannot reuse them',
      () async {
    SharedPreferences.setMockInitialValues({});

    await CacheService.instance.cacheData('device_list', {
      'devices': [
        {'id': 'old-account-gateway', 'name': 'Previous account pack'},
      ],
    });
    expect(await CacheService.instance.getCachedData('device_list'), isNotNull);

    await AuthStore.instance.clearUser();

    expect(
      await CacheService.instance.getCachedData('device_list'),
      isNull,
      reason: 'clearUser must drop cached payloads from the previous account',
    );

    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((_) async => http.Response(
            jsonEncode({'error': 'unauthorized'}),
            401,
            headers: {'content-type': 'application/json'},
          )),
    );

    await expectLater(APIClient.instance.getDevices(), throwsA(anything));
  });
}
