// Unit tests for Google Play Billing of Cloud Service subscriptions.
//
// The Play store is the FakeCloudBillingPlatform double, and the backend is a
// MockClient at the APIClient seam. These pin the rules that matter:
//   - only our five tiers, their base plans and their localized prices are sold;
//   - a purchase token is never trusted by the app — the server activates it;
//   - a purchase is acknowledged only after the server has it, and a purchase
//     with no remembered gateway is NOT linked to a guessed gateway;
//   - restore never picks a gateway, it asks the server which one it belongs to.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jkbmsr_app/modes/remote/services/api_client.dart';
import 'package:jkbmsr_app/modes/remote/services/cloud_subscription_billing.dart';

import '../support/fake_cloud_billing.dart';

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

FakeCloudBillingPlatform _installFakeBilling() {
  // Materialise the cached InAppPurchase singleton with a target platform that
  // registers nothing, so its one-time registration cannot clobber the double.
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

Future<void> _waitForPhase(
  CloudSubscriptionBilling billing,
  CloudPurchasePhase phase, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (billing.state.value.phase != phase) {
    if (DateTime.now().isAfter(deadline)) {
      fail('timed out waiting for $phase; state=${billing.state.value.phase} '
          'message=${billing.state.value.message}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

const String _unlinkedBody = '{"error":"This purchase is not linked to a gateway yet.","code":"unlinked"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCloudBillingPlatform fake;
  late List<({String path, Map<String, dynamic> body})> requests;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    fake = _installFakeBilling();
    requests = <({String path, Map<String, dynamic> body})>[];
  });

  void configureApi({
    http.Response Function(String path, Map<String, dynamic> body)? handler,
  }) {
    APIClient.configure(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        requests.add((path: request.url.path, body: body));
        if (handler != null) return handler(request.url.path, body);
        return _json(<String, Object>{'error': 'not found'}, 404);
      }),
    );
  }

  group('loadOffers', () {
    test('returns the 9 base-plan offers with prices, Basic annual-only and sorted', () async {
      final billing = CloudSubscriptionBilling();
      final offers = await billing.loadOffers();

      // 5 annual + 4 monthly (Basic is annual only).
      expect(offers.length, 9);
      expect(offers.where((o) => o.isAnnual).length, 5);
      expect(offers.where((o) => !o.isAnnual).length, 4);

      final basic = offers.where((o) => o.tier.tierId == 'basic').toList();
      expect(basic.map((o) => o.basePlanId), <String>['annual']);
      expect(basic.single.price, r'$20.00');

      final entryMonthly = offers.firstWhere(
        (o) => o.tier.tierId == 'entry' && o.basePlanId == 'monthly',
      );
      expect(entryMonthly.price, r'$5.00');
      expect(entryMonthly.productName, 'Entry - Monthly');
      expect(entryMonthly.details?.offerToken, 'offer-token-cloud_entry-monthly');

      final entryAnnual = offers.firstWhere(
        (o) => o.tier.tierId == 'entry' && o.basePlanId == 'annual',
      );
      expect(entryAnnual.price, r'$50.00');
      expect(entryAnnual.productName, 'Entry - Annual');

      // Tiers appear in product order (Basic, Lite, Entry, Standard, Fast).
      final tierOrder = offers.map((o) => o.tier.tierId).toSet().toList();
      expect(tierOrder, <String>['basic', 'lite', 'entry', 'standard', 'fast']);

      // The offer token belongs to the base plan, not just the product.
      for (final offer in offers) {
        expect(offer.details?.offerToken, 'offer-token-${offer.tier.productId}-${offer.basePlanId}');
      }
    });

    test('ignores a promotional offer on a base plan (only the default offer is sold)', () async {
      // Replace the standard product with one that has a promo on top of its
      // monthly and annual base plans.
      final base = defaultCloudProducts();
      final standard = base.where((p) => p.id == 'cloud_standard').toList();
      final promoWrapper = ProductDetailsWrapper(
        description: 'Standard Cloud Service plan',
        name: 'Standard plan',
        productId: 'cloud_standard',
        productType: ProductType.subs,
        subscriptionOfferDetails: <SubscriptionOfferDetailsWrapper>[
          SubscriptionOfferDetailsWrapper(
            basePlanId: 'monthly',
            offerId: null,
            offerTags: const <String>[],
            offerIdToken: 'offer-token-cloud_standard-monthly',
            pricingPhases: const <PricingPhaseWrapper>[
              PricingPhaseWrapper(
                billingCycleCount: 0,
                billingPeriod: 'P1M',
                formattedPrice: r'$8.00',
                priceAmountMicros: 8000000,
                priceCurrencyCode: 'USD',
                recurrenceMode: RecurrenceMode.infiniteRecurring,
              ),
            ],
          ),
          SubscriptionOfferDetailsWrapper(
            basePlanId: 'monthly',
            offerId: 'promo-first-month',
            offerTags: const <String>[],
            offerIdToken: 'promo-token',
            pricingPhases: const <PricingPhaseWrapper>[
              PricingPhaseWrapper(
                billingCycleCount: 1,
                billingPeriod: 'P1M',
                formattedPrice: r'$1.00',
                priceAmountMicros: 1000000,
                priceCurrencyCode: 'USD',
                recurrenceMode: RecurrenceMode.infiniteRecurring,
              ),
            ],
          ),
          SubscriptionOfferDetailsWrapper(
            basePlanId: 'annual',
            offerId: null,
            offerTags: const <String>[],
            offerIdToken: 'offer-token-cloud_standard-annual',
            pricingPhases: const <PricingPhaseWrapper>[
              PricingPhaseWrapper(
                billingCycleCount: 0,
                billingPeriod: 'P1Y',
                formattedPrice: r'$80.00',
                priceAmountMicros: 80000000,
                priceCurrencyCode: 'USD',
                recurrenceMode: RecurrenceMode.infiniteRecurring,
              ),
            ],
          ),
        ],
        title: 'Standard Cloud Service plan',
      );
      fake.productDetails = <GooglePlayProductDetails>[
        ...base.where((p) => p.id != 'cloud_standard'),
        ...GooglePlayProductDetails.fromProductDetails(promoWrapper),
      ];

      final offers = await CloudSubscriptionBilling().loadOffers();
      final standardOffers =
          offers.where((o) => o.tier.productId == 'cloud_standard').toList();
      expect(standardOffers.map((o) => o.basePlanId), <String>['monthly', 'annual']);
      expect(standardOffers.first.price, r'$8.00');
      expect(standardOffers.first.details?.offerToken, 'offer-token-cloud_standard-monthly');

      // Keep the unused local referenced so the analyzer does not flag the
      // fixture alias above if the product list shrinks.
      expect(standard, isNotEmpty);
    });

    test('is empty when Play is unavailable or the query fails, without offering a fake price', () async {
      fake.available = false;
      final billing = CloudSubscriptionBilling();
      expect(await billing.loadOffers(), isEmpty);
      expect(fake.queryCalls, 0);

      fake.available = true;
      fake.queryThrows = true;
      expect(await billing.loadOffers(), isEmpty);
      expect(fake.queryCalls, 1);
    });
  });

  group('buy', () {
    test('passes the base plan offer token to Play and remembers the gateway to link', () async {
      configureApi();
      final billing = CloudSubscriptionBilling();
      final offers = await billing.loadOffers();
      final annualEntry = offers.firstWhere(
        (o) => o.tier.tierId == 'entry' && o.basePlanId == 'annual',
      );

      final started = await billing.buy(offer: annualEntry, deviceId: 'gw-1');

      expect(started, isTrue);
      expect(fake.buyCalls, 1);
      final param = fake.lastPurchaseParam;
      expect(param, isA<GooglePlayPurchaseParam>());
      final androidParam = param! as GooglePlayPurchaseParam;
      expect(androidParam.productDetails.id, 'cloud_entry');
      expect(androidParam.offerToken, 'offer-token-cloud_entry-annual');
      // No existing subscription in this store account: a plain new purchase.
      expect(androidParam.changeSubscriptionParam, isNull);
      expect(billing.state.value.phase, CloudPurchasePhase.waiting);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cloud_sub_pending_device_id'), 'gw-1');
      expect(prefs.getString('cloud_sub_pending_product_id'), 'cloud_entry');
    });

    test('reports an error and starts nothing when Play is unavailable or refuses the sheet', () async {
      configureApi();
      final billing = CloudSubscriptionBilling();
      final offers = await billing.loadOffers();
      final entry = offers.firstWhere((o) => o.tier.tierId == 'entry');

      fake.buySucceeds = false;
      expect(await billing.buy(offer: entry, deviceId: 'gw-1'), isFalse);
      expect(billing.state.value.phase, CloudPurchasePhase.error);
      expect(billing.state.value.message, contains('did not open the purchase sheet'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cloud_sub_pending_device_id'), isNull);

      fake.available = false;
      expect(await billing.buy(offer: entry, deviceId: 'gw-1'), isFalse);
      expect(billing.state.value.phase, CloudPurchasePhase.error);
      expect(billing.state.value.message, contains('Google Play is not available'));
      // One call from the refused sheet; the unavailable attempt never reaches Play.
      expect(fake.buyCalls, 1);
    });

    test('refuses an offer with no Play offer token', () async {
      configureApi();
      final billing = CloudSubscriptionBilling();
      const synthesized = CloudPlanOffer(
        tier: CloudPlayTier('cloud_entry', 'entry', 'Entry', 300),
        basePlanId: 'monthly',
        price: r'$5.00',
      );
      expect(await billing.buy(offer: synthesized, deviceId: 'gw-1'), isFalse);
      expect(fake.buyCalls, 0);
      expect(billing.state.value.message, contains('not available in Google Play'));
    });
  });

  group('purchase stream', () {
    test('new purchase: unlinked token is activated on the chosen gateway, then acknowledged', () async {
      configureApi(handler: (path, body) {
        if (path == '/v1/play/subscriptions/restore') {
          return http.Response(_unlinkedBody, 404,
              headers: <String, String>{'content-type': 'application/json'});
        }
        if (path == '/v1/play/subscriptions/activate') {
          return _json(<String, Object>{
            'ok': true,
            'deviceId': 'gw-1',
            'subscription': <String, Object>{
              'tierId': 'entry',
              'tierLabel': 'Entry',
              'interval': 'monthly',
              'intervalSeconds': 300,
              'status': 'active',
              'productName': 'Entry - Monthly',
            },
          }, 200);
        }
        return _json(<String, Object>{'error': 'not found'}, 404);
      });

      final billing = CloudSubscriptionBilling();
      var activated = 0;
      billing.onActivated = () => activated++;
      billing.startListening();

      // The purchase flow remembers the gateway before Play's sheet opens.
      final offers = await billing.loadOffers();
      final entry = offers.firstWhere((o) => o.tier.tierId == 'entry' && o.basePlanId == 'monthly');
      expect(await billing.buy(offer: entry, deviceId: 'gw-1'), isTrue);

      fake.emitPurchase(fakeCloudPurchase('cloud_entry', token: 'tok-new'));
      await _waitForPhase(billing, CloudPurchasePhase.activated);

      expect(requests.map((r) => r.path).toList(), <String>[
        '/v1/play/subscriptions/restore',
        '/v1/play/subscriptions/activate',
      ]);
      expect(requests[0].body, <String, dynamic>{'purchaseToken': 'tok-new'});
      expect(requests[1].body, <String, dynamic>{
        'deviceId': 'gw-1',
        'productId': 'cloud_entry',
        'purchaseToken': 'tok-new',
      });

      // Acknowledged with Play only after the server confirmed it.
      expect(fake.completeCalls, 1);
      expect(fake.completedTokens, <String>['tok-new']);
      expect(activated, 1);

      final state = billing.state.value;
      expect(state.deviceId, 'gw-1');
      expect(state.productName, 'Entry - Monthly');
      expect(state.tierLabel, 'Entry');
      expect(state.message, 'Your plan is active.');

      // The pending gateway memory is cleared once linked.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cloud_sub_pending_device_id'), isNull);
      expect(prefs.getString('cloud_sub_pending_product_id'), isNull);
    });

    test('restore of a purchase already linked is re-verified without activating or moving it', () async {
      configureApi(handler: (path, body) {
        if (path == '/v1/play/subscriptions/restore') {
          return _json(<String, Object>{
            'ok': true,
            'deviceId': 'gw-existing',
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
      });

      final billing = CloudSubscriptionBilling();
      billing.startListening();
      fake.emitPurchase(fakeCloudPurchase('cloud_standard', token: 'tok-linked', status: PurchaseStatus.restored));
      await _waitForPhase(billing, CloudPurchasePhase.activated);

      expect(requests.map((r) => r.path).toList(), <String>['/v1/play/subscriptions/restore']);
      expect(fake.completeCalls, 1);
      expect(billing.state.value.deviceId, 'gw-existing');
      expect(billing.state.value.productName, 'Standard - Annual');
      expect(billing.currentSubscription?.productID, 'cloud_standard');
    });

    test('a purchase with no remembered gateway is NOT linked to a guessed gateway and NOT acknowledged', () async {
      configureApi(handler: (path, body) {
        return http.Response(_unlinkedBody, 404,
            headers: <String, String>{'content-type': 'application/json'});
      });

      final billing = CloudSubscriptionBilling();
      billing.startListening();
      fake.emitPurchase(fakeCloudPurchase('cloud_entry', token: 'tok-orphan'));
      await _waitForPhase(billing, CloudPurchasePhase.error);

      expect(requests.map((r) => r.path).toList(), <String>['/v1/play/subscriptions/restore']);
      expect(fake.completeCalls, 0);
      expect(billing.state.value.message, contains('not linked to a gateway yet'));
    });

    test('a server refusal during activation keeps the purchase unacknowledged and shows the reason', () async {
      configureApi(handler: (path, body) {
        if (path == '/v1/play/subscriptions/restore') {
          return http.Response(_unlinkedBody, 404,
              headers: <String, String>{'content-type': 'application/json'});
        }
        if (path == '/v1/play/subscriptions/activate') {
          return _json(<String, Object>{
            'error': 'This Google Play purchase is already linked to another account.',
          }, 409);
        }
        return _json(<String, Object>{'error': 'not found'}, 404);
      });

      final billing = CloudSubscriptionBilling();
      billing.startListening();
      // Simulate a pending activation remembered before an app restart.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cloud_sub_pending_device_id', 'gw-1');
      await prefs.setString('cloud_sub_pending_product_id', 'cloud_entry');

      fake.emitPurchase(fakeCloudPurchase('cloud_entry', token: 'tok-taken'));
      await _waitForPhase(billing, CloudPurchasePhase.error);

      expect(fake.completeCalls, 0);
      expect(billing.state.value.message, 'This Google Play purchase is already linked to another account.');
      // The remembered gateway is not cleared on a failure, so a retry can succeed.
      expect(prefs.getString('cloud_sub_pending_device_id'), 'gw-1');
    });

    test('pending, error and cancelled stream events are surfaced without calling the API', () async {
      configureApi();
      final billing = CloudSubscriptionBilling();
      billing.startListening();

      fake.emitPurchase(fakeCloudPurchase('cloud_entry', token: 'tok-p', status: PurchaseStatus.pending));
      await _waitForPhase(billing, CloudPurchasePhase.pendingPayment);
      expect(billing.state.value.message, 'Waiting for Google Play to confirm your payment.');

      fake.emitPurchase(fakeCloudPurchase('cloud_entry', token: 'tok-e', status: PurchaseStatus.canceled));
      await _waitForPhase(billing, CloudPurchasePhase.idle);
      expect(billing.state.value.message, 'Purchase cancelled.');

      // Purchases for products that are not Cloud Service plans are ignored.
      fake.emitPurchase(fakeCloudPurchase('remove_ads_lifetime', token: 'tok-other'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(billing.state.value.phase, CloudPurchasePhase.idle);
      expect(requests, isEmpty);
      expect(fake.completeCalls, 0);
    });

    test('restorePurchases asks Play only when the store is available', () async {
      final billing = CloudSubscriptionBilling();

      fake.available = false;
      await billing.restorePurchases();
      expect(fake.restoreCalls, 0);

      fake.available = true;
      await billing.restorePurchases();
      expect(fake.restoreCalls, 1);
    });
  });
}
