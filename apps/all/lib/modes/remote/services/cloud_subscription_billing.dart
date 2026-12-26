import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart' show ReplacementMode;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

/// A paid Cloud Service tier as sold through Google Play.
///
/// One Play subscription product per tier (`cloud_<tierId>`); the billing
/// interval is a base plan inside it (`monthly`, `annual`). The server stores
/// the pair as `cloud_<tierId>:<basePlanId>`. Keep these ids in step with
/// `backend/src/services/playProducts.ts` and the Play Console products
/// created on 2026-12-18.
class CloudPlayTier {
  final String productId;
  final String tierId;
  final String label;
  final int intervalSeconds;
  final bool monthlyAvailable;

  const CloudPlayTier(
    this.productId,
    this.tierId,
    this.label,
    this.intervalSeconds, {
    this.monthlyAvailable = true,
  });
}

const List<CloudPlayTier> kCloudPlayTiers = <CloudPlayTier>[
  CloudPlayTier('cloud_basic', 'basic', 'Basic', 1800, monthlyAvailable: false),
  CloudPlayTier('cloud_lite', 'lite', 'Lite', 900),
  CloudPlayTier('cloud_entry', 'entry', 'Entry', 300),
  CloudPlayTier('cloud_standard', 'standard', 'Standard', 60),
  CloudPlayTier('cloud_fast', 'fast', 'Fast', 30),
];

CloudPlayTier? cloudPlayTierForProduct(String productId) {
  for (final tier in kCloudPlayTiers) {
    if (tier.productId == productId) return tier;
  }
  return null;
}

/// One purchasable option: a tier and one of its Play base plans, with the
/// localized price Play returned for this account.
@immutable
class CloudPlanOffer {
  const CloudPlanOffer({
    required this.tier,
    required this.basePlanId,
    required this.price,
    this.details,
  });

  final CloudPlayTier tier;

  /// Play base plan id: `monthly` or `annual`.
  final String basePlanId;

  /// Localized price string exactly as Play returned it (e.g. "$5.00").
  final String price;

  /// The Play product detail carrying the offer token, when it came from a
  /// live store query. Null for offers synthesized by a test double that only
  /// needs to render.
  final GooglePlayProductDetails? details;

  bool get isAnnual => basePlanId == 'annual';

  String get productName => '${tier.label} - ${isAnnual ? 'Annual' : 'Monthly'}';
}

enum CloudPurchasePhase { idle, waiting, pendingPayment, verifying, activated, error }

/// The latest outcome of a Play subscription purchase or restore, for the plan
/// screen to render. Only one purchase flow runs at a time.
@immutable
class CloudPurchaseState {
  const CloudPurchaseState({
    this.phase = CloudPurchasePhase.idle,
    this.message,
    this.deviceId,
    this.productName,
    this.tierLabel,
    this.interval,
  });

  final CloudPurchasePhase phase;
  final String? message;

  /// Gateway the activated plan is linked to (returned by the server).
  final String? deviceId;
  final String? productName;
  final String? tierLabel;
  final String? interval;

  bool get busy => phase == CloudPurchasePhase.waiting || phase == CloudPurchasePhase.verifying;
}

/// Google Play Billing for Cloud Service subscriptions.
///
/// The app opens the Play purchase sheet, then hands the purchase token to the
/// backend. The backend is the authority: it verifies the token with the Play
/// Developer API and links it to the gateway the user chose. This class never
/// grants a plan on its own — it only reports what the server confirmed.
///
/// Restoring a purchase that this account already owns never picks a gateway:
/// the server answers which gateway it belongs to (or `unlinked`, in which case
/// the gateway remembered from the purchase flow is used).
class CloudSubscriptionBilling {
  CloudSubscriptionBilling({APIClient? apiClient, InAppPurchase? iap})
      : _api = apiClient ?? APIClient.instance,
        _iap = iap ?? InAppPurchase.instance;

  /// Upper bound on any single Play Billing call, so a slow or wedged Play
  /// Store cannot hold the plan screen hostage.
  static const Duration billingTimeout = Duration(seconds: 8);
  static const String playSubscriptionsUrl =
      'https://play.google.com/store/account/subscriptions';

  static const String _pendingDeviceKey = 'cloud_sub_pending_device_id';
  static const String _pendingProductKey = 'cloud_sub_pending_product_id';

  final APIClient _api;
  final InAppPurchase _iap;

  final ValueNotifier<CloudPurchaseState> state =
      ValueNotifier<CloudPurchaseState>(const CloudPurchaseState());

  /// Called after the server activates (or re-verifies) a plan, so the owner
  /// screen can reload the gateway's current plan.
  VoidCallback? onActivated;

  StreamSubscription<List<PurchaseDetails>>? _subscription;
  PurchaseDetails? _currentSubscription;
  bool _available = false;

  /// The Play subscription this account currently owns on this store account,
  /// once the purchase stream has re-delivered it. Used as the old purchase
  /// when changing plans, so Play can prorate the difference.
  PurchaseDetails? get currentSubscription => _currentSubscription;

  bool get storeAvailable => _available;

  Future<bool> ensureAvailable() async {
    try {
      _available = await _iap.isAvailable().timeout(billingTimeout);
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  /// Attach the single purchase-stream listener. Safe to call more than once.
  void startListening() {
    if (_subscription != null) return;
    try {
      _subscription = _iap.purchaseStream.listen(
        _onPurchases,
        onError: (Object _) {
          // A store-side stream error is not a failed purchase; the next
          // restore or purchase until will report the real state.
        },
      );
    } catch (_) {
      // No billing implementation on this platform. [ensureAvailable] then
      // reports false and the screen says Play is unavailable.
    }
  }

  /// Ask Play which subscriptions this account owns. The answer arrives on the
  /// purchase stream (as `restored` purchases) and is verified with the server
  /// by [_onPurchases].
  Future<void> restorePurchases() async {
    if (!await ensureAvailable()) return;
    startListening();
    try {
      await _iap.restorePurchases().timeout(billingTimeout);
    } catch (_) {
      // Restoration is best-effort; the screen still lets the user buy.
    }
  }

  /// The Cloud Service plans this Play account can buy, with its localized
  /// prices. Empty when Play is unavailable or the products are not published.
  Future<List<CloudPlanOffer>> loadOffers() async {
    if (!await ensureAvailable()) return const <CloudPlanOffer>[];
    try {
      final response = await _iap
          .queryProductDetails(kCloudPlayTiers.map((tier) => tier.productId).toSet())
          .timeout(billingTimeout);
      final offers = <CloudPlanOffer>[];
      final seen = <String>{};
      for (final product in response.productDetails) {
        final tier = cloudPlayTierForProduct(product.id);
        if (tier == null) continue;
        if (product is! GooglePlayProductDetails) continue;
        final index = product.subscriptionIndex;
        final offersList = product.productDetails.subscriptionOfferDetails;
        if (index == null || offersList == null || index < 0 || index >= offersList.length) continue;
        final offerDetails = offersList[index];
        // Only the base plan's default offer is ours to sell; a promotional
        // offer with its own id is not something the server prices.
        if (offerDetails.offerId != null && offerDetails.offerId!.isNotEmpty) continue;
        final basePlanId = offerDetails.basePlanId;
        if (basePlanId != 'monthly' && basePlanId != 'annual') continue;
        if (basePlanId == 'monthly' && !tier.monthlyAvailable) continue;
        final key = '${tier.productId}:$basePlanId';
        if (!seen.add(key)) continue;
        offers.add(
          CloudPlanOffer(
            tier: tier,
            basePlanId: basePlanId,
            price: product.price,
            details: product,
          ),
        );
      }
      offers.sort((a, b) {
        final byTier = kCloudPlayTiers.indexOf(a.tier).compareTo(kCloudPlayTiers.indexOf(b.tier));
        if (byTier != 0) return byTier;
        return (a.isAnnual ? 1 : 0).compareTo(b.isAnnual ? 1 : 0);
      });
      return offers;
    } catch (_) {
      return const <CloudPlanOffer>[];
    }
  }

  /// Start the Play purchase sheet for [offer], to be attached to [deviceId]
  /// once the server verifies the purchase.
  Future<bool> buy({required CloudPlanOffer offer, required String deviceId}) async {
    if (!await ensureAvailable()) {
      _publish(const CloudPurchaseState(
        phase: CloudPurchasePhase.error,
        message: 'Google Play is not available on this device.',
      ));
      return false;
    }
    final details = offer.details;
    final offerToken = details?.offerToken;
    if (details == null || offerToken == null || offerToken.isEmpty) {
      _publish(const CloudPurchaseState(
        phase: CloudPurchasePhase.error,
        message: 'This plan is not available in Google Play right now.',
      ));
      return false;
    }
    startListening();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingDeviceKey, deviceId);
    await prefs.setString(_pendingProductKey, offer.tier.productId);
    _publish(CloudPurchaseState(
      phase: CloudPurchasePhase.waiting,
      deviceId: deviceId,
      productName: offer.productName,
      tierLabel: offer.tier.label,
      interval: offer.basePlanId,
    ));

    final existing = _currentSubscription;
    final change = existing is GooglePlayPurchaseDetails
        ? ChangeSubscriptionParam(
            oldPurchaseDetails: existing,
            replacementMode: ReplacementMode.withTimeProration,
          )
        : null;
    try {
      final started = await _iap
          .buyNonConsumable(
            purchaseParam: GooglePlayPurchaseParam(
              productDetails: details,
              offerToken: offerToken,
              changeSubscriptionParam: change,
            ),
          )
          .timeout(billingTimeout);
      if (!started) {
        await _clearPending();
        _publish(const CloudPurchaseState(
          phase: CloudPurchasePhase.error,
          message: 'Google Play did not open the purchase sheet. Try again.',
        ));
      }
      return started;
    } catch (_) {
      await _clearPending();
      _publish(const CloudPurchaseState(
        phase: CloudPurchasePhase.error,
        message: 'Could not reach Google Play. Try again when you are online.',
      ));
      return false;
    }
  }

  void _onPurchases(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      if (cloudPlayTierForProduct(purchase.productID) == null) continue;
      switch (purchase.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _currentSubscription = purchase;
          unawaited(_verifyAndComplete(purchase));
          break;
        case PurchaseStatus.pending:
          _publish(const CloudPurchaseState(
            phase: CloudPurchasePhase.pendingPayment,
            message: 'Waiting for Google Play to confirm your payment.',
          ));
          break;
        case PurchaseStatus.error:
          unawaited(_clearPending());
          _publish(CloudPurchaseState(
            phase: CloudPurchasePhase.error,
            message: purchase.error?.message.isNotEmpty == true
                ? purchase.error!.message
                : 'Google Play could not complete the purchase.',
          ));
          break;
        case PurchaseStatus.canceled:
          unawaited(_clearPending());
          _publish(const CloudPurchaseState(phase: CloudPurchasePhase.idle, message: 'Purchase cancelled.'));
          break;
      }
    }
  }

  Future<void> _verifyAndComplete(PurchaseDetails purchase) async {
    final tier = cloudPlayTierForProduct(purchase.productID)!;
    final token = purchase.verificationData.serverVerificationData;
    if (token.isEmpty) {
      _publish(const CloudPurchaseState(
        phase: CloudPurchasePhase.error,
        message: 'Google Play returned no purchase token.',
      ));
      return;
    }
    _publish(CloudPurchaseState(
      phase: CloudPurchasePhase.verifying,
      tierLabel: tier.label,
      message: 'Confirming your plan with Google Play…',
    ));

    Map<String, dynamic> result;
    try {
      try {
        result = await _api.restorePlaySubscription(purchaseToken: token);
      } on PlaySubscriptionUnlinkedException {
        // A new purchase: attach it to the gateway that started the purchase
        // flow. Never guess a gateway — without the remembered one, leave the
        // purchase unacknowledged and tell the user.
        final prefs = await SharedPreferences.getInstance();
        final deviceId = prefs.getString(_pendingDeviceKey);
        final productId = prefs.getString(_pendingProductKey);
        if (deviceId == null || deviceId.isEmpty || productId != purchase.productID) {
          _publish(const CloudPurchaseState(
            phase: CloudPurchasePhase.error,
            message: 'Google Play confirmed a purchase, but it is not linked to a gateway yet. '
                'Open the plan screen for your gateway to finish linking it.',
          ));
          return;
        }
        result = await _api.activatePlaySubscription(
          deviceId: deviceId,
          productId: purchase.productID,
          purchaseToken: token,
        );
      }
    } catch (error) {
      _publish(CloudPurchaseState(
        phase: CloudPurchasePhase.error,
        message: _messageOf(error),
      ));
      return;
    }

    // The server has the verified subscription. Acknowledge the purchase with
    // Play so it is not refunded after three days; an already-acknowledged
    // purchase throwing here is harmless.
    try {
      await _iap.completePurchase(purchase).timeout(billingTimeout);
    } catch (_) {}
    await _clearPending();

    final subscription = (result['subscription'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final deviceId = result['deviceId'] as String?;
    _publish(CloudPurchaseState(
      phase: CloudPurchasePhase.activated,
      deviceId: deviceId,
      productName: subscription['productName'] as String?,
      tierLabel: subscription['tierLabel'] as String?,
      interval: subscription['interval'] as String?,
      message: subscription['status'] == 'active'
          ? 'Your plan is active.'
          : 'Google Play confirmed this subscription, but it is no longer active.',
    ));
    onActivated?.call();
  }

  static String _messageOf(Object error) {
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text;
  }

  Future<void> _clearPending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_pendingDeviceKey);
      await prefs.remove(_pendingProductKey);
    } catch (_) {}
  }

  void _publish(CloudPurchaseState next) {
    state.value = next;
  }

  @visibleForTesting
  PurchaseDetails? debugSetCurrentSubscription(PurchaseDetails? purchase) {
    final previous = _currentSubscription;
    _currentSubscription = purchase;
    return previous;
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
