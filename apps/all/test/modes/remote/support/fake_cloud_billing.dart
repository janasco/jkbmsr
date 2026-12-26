// Test double for the Google Play Billing side of Cloud Service subscriptions.
//
// The Dart VM has no Play Store, so `InAppPurchasePlatform.instance` is swapped
// for this fake in tests and `InAppPurchase.instance` then talks to it. It can
// answer product queries with real GooglePlayProductDetails (built from the
// same wrappers the Android plugin uses), record every buy/complete call, and
// push purchase-stream events the way Play does after the purchase sheet.
import 'dart:async';

import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

import 'package:jkbmsr_app/modes/remote/services/cloud_subscription_billing.dart';

class FakeCloudBillingPlatform extends InAppPurchasePlatform {
  FakeCloudBillingPlatform();

  bool available = true;
  bool queryThrows = false;
  bool buySucceeds = true;
  bool restoresAnswer = true;

  /// When set, returned from queryProductDetails instead of the 5 default
  /// tiers built by [defaultCloudProducts].
  List<GooglePlayProductDetails>? productDetails;

  final StreamController<List<PurchaseDetails>> _purchases =
      StreamController<List<PurchaseDetails>>.broadcast();

  int isAvailableCalls = 0;
  int queryCalls = 0;
  int restoreCalls = 0;
  int buyCalls = 0;
  int completeCalls = 0;

  final List<String> boughtProductIds = <String>[];
  final List<String> completedProductIds = <String>[];
  final List<String> completedTokens = <String>[];
  PurchaseParam? lastPurchaseParam;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _purchases.stream;

  @override
  Future<bool> isAvailable() async {
    isAvailableCalls++;
    return available;
  }

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) async {
    queryCalls++;
    if (queryThrows) {
      throw StateError('store query failed');
    }
    final all = productDetails ?? defaultCloudProducts();
    final matched = all.where((p) => identifiers.contains(p.id)).toList(growable: false);
    return ProductDetailsResponse(
      productDetails: matched,
      notFoundIDs: identifiers.difference(matched.map((p) => p.id).toSet()).toList(),
    );
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    restoreCalls++;
    if (!restoresAnswer) return;
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    buyCalls++;
    lastPurchaseParam = purchaseParam;
    boughtProductIds.add(purchaseParam.productDetails.id);
    return buySucceeds;
  }

  @override
  Future<bool> buyConsumable({
    required PurchaseParam purchaseParam,
    bool autoConsume = true,
  }) async {
    return false;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completeCalls++;
    completedProductIds.add(purchase.productID);
    completedTokens.add(purchase.verificationData.serverVerificationData);
  }

  void emitPurchase(PurchaseDetails purchase) {
    _purchases.add(<PurchaseDetails>[purchase]);
  }

  void emitPurchases(List<PurchaseDetails> purchases) {
    _purchases.add(purchases);
  }

  Future<void> close() => _purchases.close();
}

const Map<String, List<String>> _defaultPrices = <String, List<String>>{
  // productId: [monthly, annual]
  'cloud_basic': <String>['\$2.00', '\$20.00'],
  'cloud_lite': <String>['\$3.00', '\$30.00'],
  'cloud_entry': <String>['\$5.00', '\$50.00'],
  'cloud_standard': <String>['\$8.00', '\$80.00'],
  'cloud_fast': <String>['\$12.00', '\$120.00'],
};

SubscriptionOfferDetailsWrapper _offer({
  required String productId,
  required String basePlanId,
  required String price,
  String? offerId,
}) {
  final annual = basePlanId == 'annual';
  return SubscriptionOfferDetailsWrapper(
    basePlanId: basePlanId,
    offerId: offerId,
    offerTags: const <String>[],
    offerIdToken: 'offer-token-$productId-$basePlanId${offerId == null ? '' : '-$offerId'}',
    pricingPhases: <PricingPhaseWrapper>[
      PricingPhaseWrapper(
        billingCycleCount: 0,
        billingPeriod: annual ? 'P1Y' : 'P1M',
        formattedPrice: price,
        priceAmountMicros: 5000000,
        priceCurrencyCode: 'USD',
        recurrenceMode: RecurrenceMode.infiniteRecurring,
      ),
    ],
  );
}

/// The 9 Play subscription offers (5 annual + 4 monthly; Basic is annual-only),
/// as `GooglePlayProductDetails.fromProductDetails` builds them from Play's
/// ProductDetailsWrapper: one entry per base plan, with `subscriptionIndex`
/// pointing at that base plan and `offerToken` carrying its token.
List<GooglePlayProductDetails> defaultCloudProducts({
  Map<String, List<String>> prices = _defaultPrices,
}) {
  final detailList = <GooglePlayProductDetails>[];
  for (final tier in kCloudPlayTiers) {
    final tierPrices = prices[tier.productId]!;
    final offers = <SubscriptionOfferDetailsWrapper>[];
    if (tier.monthlyAvailable) {
      offers.add(_offer(
        productId: tier.productId,
        basePlanId: 'monthly',
        price: tierPrices[0],
      ));
    }
    offers.add(_offer(
      productId: tier.productId,
      basePlanId: 'annual',
      price: tierPrices[1],
    ));
    final wrapper = ProductDetailsWrapper(
      description: '${tier.label} Cloud Service plan',
      name: '${tier.label} plan',
      productId: tier.productId,
      productType: ProductType.subs,
      subscriptionOfferDetails: offers,
      title: '${tier.label} Cloud Service plan',
    );
    detailList.addAll(GooglePlayProductDetails.fromProductDetails(wrapper));
  }
  return detailList;
}

PurchaseDetails fakeCloudPurchase(
  String productId, {
  String token = 'purchase-token',
  PurchaseStatus status = PurchaseStatus.purchased,
}) {
  return PurchaseDetails(
    purchaseID: 'order-1',
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: 'fake-local',
      serverVerificationData: token,
      source: 'test',
    ),
    transactionDate: '1766000000000',
    status: status,
  );
}
