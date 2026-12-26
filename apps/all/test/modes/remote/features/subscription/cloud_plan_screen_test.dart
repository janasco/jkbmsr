// Widget tests for the Google Play Cloud Service plan screen (Settings → plan).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/features/subscription/cloud_plan_screen.dart';
import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/services/cloud_subscription_billing.dart';
import 'package:jkbmsr_app/modes/remote/widgets/shared/design_system/theme.dart';

import '../../support/fake_cloud_billing.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

FakeCloudBillingPlatform _installFakeBilling() {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  try {
    InAppPurchase.instance;
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
  final fake = FakeCloudBillingPlatform();
  InAppPurchasePlatform.instance = fake;
  addTearDown(() async {
    InAppPurchasePlatform.instance = fake;
    await fake.close();
  });
  return fake;
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder, {int maxFrames = 80}) async {
  for (var i = 0; i < maxFrames; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 10));
  }
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCloudBillingPlatform fake;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    fake = _installFakeBilling();
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    VoidCallback? onActivated,
    Future<bool> Function(Uri uri)? linkLauncher,
    String deviceId = 'gw-1',
  }) async {
    tester.view.physicalSize = const Size(420, 1500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final billing = CloudSubscriptionBilling(iap: InAppPurchase.instance);
    await tester.pumpWidget(MaterialApp(
      theme: JKBMSRTheme.darkTheme,
      home: CloudPlanScreen(
        deviceId: deviceId,
        gatewayName: 'Home Battery',
        billing: billing,
        onActivated: onActivated,
        linkLauncher: linkLauncher,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('shows Play prices per period, defaults to Entry monthly, and keeps Basic annual-only',
      (tester) async {
    await pumpScreen(tester);

    // Header and tier list.
    expect(find.text('Home Battery'), findsOneWidget);
    expect(find.text('Cloud Service plan'), findsOneWidget);
    for (final label in <String>['Basic', 'Lite', 'Entry', 'Standard', 'Fast']) {
      expect(find.text(label), findsOneWidget);
    }

    // Monthly is the default view: Entry is selected and priced per month.
    expect(find.text(r'$5.00/mo'), findsOneWidget);
    expect(find.text('Subscribe to Entry with Google Play'), findsOneWidget);
    // Basic has no monthly base plan, so it is not selectable in this view.
    expect(find.text('Annual only'), findsOneWidget);
    expect(find.text(r'$20.00/mo'), findsNothing);

    // Choosing Standard updates the button and the summary line.
    await tester.tap(find.text('Standard'));
    await tester.pump();
    expect(find.text('Subscribe to Standard with Google Play'), findsOneWidget);
    expect(find.text(r'Standard - Monthly · $8.00/mo'), findsOneWidget);

    // Annual shows yearly prices and enables Basic.
    await tester.tap(find.text('Annual'));
    await tester.pump();
    expect(find.text(r'$20.00/yr'), findsOneWidget);
    expect(find.text('Annual only'), findsNothing);
    await tester.tap(find.text('Basic'));
    await tester.pump();
    expect(find.text('Subscribe to Basic with Google Play'), findsOneWidget);

    // Switching back to Monthly while Basic is selected cannot leave an
    // unpurchasable choice selected.
    await tester.tap(find.text('Monthly'));
    await tester.pump();
    expect(find.text('Subscribe to Basic with Google Play'), findsNothing);
  });

  testWidgets('Manage in Google Play opens Play subscriptions, not a web checkout', (tester) async {
    Uri? launched;
    await pumpScreen(tester, linkLauncher: (uri) async {
      launched = uri;
      return true;
    });

    await tester.tap(find.text('Manage in Google Play'));
    await tester.pump();
    expect(launched, Uri.parse('https://play.google.com/store/account/subscriptions'));
  });

  testWidgets('buying opens Play with the chosen base plan, verifies on the server, and refreshes the plan',
      (tester) async {
    final requests = <Map<String, dynamic>>[];
    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        requests.add(<String, dynamic>{
          'path': request.url.path,
          'body': request.body.isEmpty ? null : jsonDecode(request.body),
        });
        if (request.url.path == '/v1/play/subscriptions/restore') {
          return _json(<String, Object>{
            'error': 'This purchase is not linked to a gateway yet.',
            'code': 'unlinked',
          }, 404);
        }
        if (request.url.path == '/v1/play/subscriptions/activate') {
          return _json(<String, Object>{
            'ok': true,
            'deviceId': 'gw-1',
            'subscription': <String, Object>{
              'tierId': 'entry',
              'tierLabel': 'Entry',
              'interval': 'annual',
              'intervalSeconds': 300,
              'status': 'active',
              'productName': 'Entry - Annual',
            },
          }, 200);
        }
        return _json(<String, Object>{'error': 'not found'}, 404);
      }),
    );

    var activated = 0;
    await pumpScreen(tester, onActivated: () => activated++);

    await tester.tap(find.text('Annual'));
    await tester.pump();
    await tester.tap(find.text('Subscribe to Entry with Google Play'));
    await tester.pump();

    expect(fake.buyCalls, 1);
    expect(fake.boughtProductIds, <String>['cloud_entry']);
    expect(
      (fake.lastPurchaseParam! as dynamic).offerToken,
      'offer-token-cloud_entry-annual',
    );

    // Play takes a moment, then reports the purchase as purchased.
    fake.emitPurchase(fakeCloudPurchase('cloud_entry', token: 'tok-screen'));
    await _pumpUntil(tester, find.text('Your plan is active.'));

    expect(activated, 1);
    expect(fake.completedTokens, <String>['tok-screen']);
    expect(requests.last['path'], '/v1/play/subscriptions/activate');
    expect(requests.last['body'], <String, dynamic>{
      'deviceId': 'gw-1',
      'productId': 'cloud_entry',
      'purchaseToken': 'tok-screen',
    });
  });

  testWidgets('restoring a subscription on open links the server result, not a new purchase',
      (tester) async {
    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        if (request.url.path == '/v1/play/subscriptions/restore') {
          return _json(<String, Object>{
            'ok': true,
            'deviceId': 'gw-1',
            'subscription': <String, Object>{
              'tierId': 'standard',
              'tierLabel': 'Standard',
              'interval': 'annual',
              'intervalSeconds': 60,
              'status': 'active',
              'productName': 'Standard - Annual',
            },
          }, 200);
        }
        return _json(<String, Object>{'error': 'not found'}, 404);
      }),
    );

    var activated = 0;
    await pumpScreen(tester, onActivated: () => activated++);
    expect(fake.restoreCalls, greaterThanOrEqualTo(1));

    fake.emitPurchase(fakeCloudPurchase('cloud_standard', token: 'tok-restore', status: PurchaseStatus.restored));
    await _pumpUntil(tester, find.text('Your plan is active.'));

    expect(fake.buyCalls, 0);
    expect(activated, 1);
    expect(fake.completedTokens, <String>['tok-restore']);
  });

  testWidgets('an unavailable store shows a plain reason and Try again loads offers when it recovers',
      (tester) async {
    fake.available = false;
    await pumpScreen(tester);

    expect(find.text('Google Play plans are not available right now.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Subscribe to Entry with Google Play'), findsNothing);

    fake.available = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Google Play plans are not available right now.'), findsNothing);
    expect(find.text('Subscribe to Entry with Google Play'), findsOneWidget);
  });
}
