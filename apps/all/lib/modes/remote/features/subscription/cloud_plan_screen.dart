import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/cloud_subscription_billing.dart';
import '../../widgets/shared/design_system/colors.dart';
import '../../widgets/shared/design_system/tokens.dart';
import '../../widgets/shared/design_system/typography.dart';

/// Buy or change a gateway's Cloud Service plan through Google Play Billing.
///
/// Reached from Settings → Gateway → Cloud Service plan. The screen asks Play
/// for the localized prices (one product per tier, a monthly and an annual
/// base plan), lets the owner pick a tier and period, opens the Play purchase
/// sheet, and then waits for the server to confirm the purchase token before
/// calling it active. Nothing on this screen grants a plan by itself.
class CloudPlanScreen extends StatefulWidget {
  const CloudPlanScreen({
    super.key,
    required this.deviceId,
    this.gatewayName,
    this.billing,
    this.onActivated,
    this.linkLauncher,
  });

  final String deviceId;
  final String? gatewayName;

  /// Injected in tests; the screen creates its own when omitted.
  final CloudSubscriptionBilling? billing;

  /// Called after the server activates or re-verifies a plan for this account,
  /// so the settings screen can reload this gateway's plan.
  final VoidCallback? onActivated;

  /// Injected external-link launcher for tests; defaults to url_launcher.
  final Future<bool> Function(Uri uri)? linkLauncher;

  @override
  State<CloudPlanScreen> createState() => _CloudPlanScreenState();
}

class _CloudPlanScreenState extends State<CloudPlanScreen> {
  late final CloudSubscriptionBilling _billing;
  late final bool _ownsBilling;

  List<CloudPlanOffer>? _offers;
  bool _loading = true;
  bool _loadFailed = false;
  bool _annual = false;
  String? _selectedKey; // "<productId>:<basePlanId>"

  @override
  void initState() {
    super.initState();
    _ownsBilling = widget.billing == null;
    _billing = widget.billing ?? CloudSubscriptionBilling();
    _billing.onActivated = widget.onActivated;
    _billing.state.addListener(_onStateChanged);
    _billing.startListening();
    _load();
    unawaited(_billing.restorePurchases());
  }

  @override
  void dispose() {
    _billing.state.removeListener(_onStateChanged);
    if (_ownsBilling) {
      _billing.onActivated = null;
      unawaited(_billing.dispose());
    }
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    final offers = await _billing.loadOffers();
    if (!mounted) return;
    setState(() {
      _offers = offers;
      _loading = false;
      _loadFailed = offers.isEmpty;
      if (offers.isNotEmpty && _selectedKey == null) {
        // Default to the Entry tier in the period currently shown, so the
        // first tap is a plan the pricing page already recommends.
        final period = _annual ? 'annual' : 'monthly';
        final preferred = offers.where(
          (o) => o.tier.tierId == 'entry' && o.basePlanId == period,
        );
        final fallback = offers.where((o) => o.basePlanId == period);
        final pick = preferred.isNotEmpty
            ? preferred.first
            : (fallback.isNotEmpty ? fallback.first : offers.first);
        _selectedKey = _offerKey(pick);
        if (pick.basePlanId == 'annual') _annual = true;
      }
    });
  }

  static String _offerKey(CloudPlanOffer offer) => '${offer.tier.productId}:${offer.basePlanId}';

  CloudPlanOffer? _offerFor(CloudPlayTier tier) {
    final offers = _offers;
    if (offers == null) return null;
    final period = _annual ? 'annual' : 'monthly';
    for (final offer in offers) {
      if (offer.tier.productId == tier.productId && offer.basePlanId == period) {
        return offer;
      }
    }
    return null;
  }

  CloudPlanOffer? get _selectedOffer {
    final offers = _offers;
    final key = _selectedKey;
    if (offers == null || key == null) return null;
    for (final offer in offers) {
      if (_offerKey(offer) == key) return offer;
    }
    return null;
  }

  void _setPeriod(bool annual) {
    if (_annual == annual) return;
    setState(() {
      _annual = annual;
      // A tier that has no monthly base plan (Basic) cannot stay selected in
      // the monthly view; fall back to the first tier that is purchasable.
      final current = _selectedOffer;
      if (current != null) {
        final stillAvailable = _offers?.any(
          (o) => o.tier.productId == current.tier.productId && o.basePlanId == (annual ? 'annual' : 'monthly'),
        );
        if (stillAvailable == true) {
          _selectedKey = '${current.tier.productId}:${annual ? 'annual' : 'monthly'}';
          return;
        }
      }
      final candidates = (_offers ?? const <CloudPlanOffer>[]).where(
        (o) => o.basePlanId == (annual ? 'annual' : 'monthly'),
      );
      if (candidates.isNotEmpty) _selectedKey = _offerKey(candidates.first);
    });
  }

  Future<void> _launch(Uri uri) async {
    final launcher = widget.linkLauncher;
    var opened = false;
    try {
      opened = launcher != null
          ? await launcher(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open ${uri.toString()}')),
      );
    }
  }

  Future<void> _subscribe(CloudPlanOffer offer) async {
    await _billing.buy(offer: offer, deviceId: widget.deviceId);
  }

  static String intervalLabel(int seconds) {
    if (seconds < 60) return 'every $seconds seconds';
    if (seconds == 60) return 'every minute';
    return 'every ${seconds ~/ 60} minutes';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = _billing.state.value;
    final selected = _selectedOffer;
    final hasPlaySubscription = _billing.currentSubscription != null;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        title: const Text('Cloud Service plan'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(JKBMSRTokens.space16),
          children: [
            Text(
              widget.gatewayName ?? 'This gateway',
              style: JKBMSRTypography.cardHeading.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: JKBMSRTokens.space4),
            Text(
              'Choose how often this gateway sends telemetry. Google Play handles the payment, '
              'renewals and cancellation for Cloud Service plans.',
              style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: JKBMSRTokens.space16),
            if (_loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: JKBMSRTokens.space32),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: JKBMSRTokens.space12),
                    Text(
                      'Loading Google Play plans…',
                      style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              )
            else if (_loadFailed)
              _unavailableCard(colors)
            else ...[
              _periodToggle(colors, state.busy),
              const SizedBox(height: JKBMSRTokens.space12),
              for (final tier in kCloudPlayTiers) ...[
                _tierCard(colors, tier, state.busy),
                const SizedBox(height: JKBMSRTokens.space8),
              ],
              const SizedBox(height: JKBMSRTokens.space8),
              FilledButton(
                onPressed: selected == null || state.busy ? null : () => _subscribe(selected),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(
                  state.phase == CloudPurchasePhase.waiting
                      ? 'Opening Google Play…'
                      : hasPlaySubscription
                          ? 'Change plan in Google Play'
                          : 'Subscribe${selected != null ? ' to ${selected.tier.label}' : ''} with Google Play',
                ),
              ),
              const SizedBox(height: JKBMSRTokens.space4),
              if (selected != null)
                Text(
                  '${selected.productName} · ${selected.price}${selected.isAnnual ? '/yr' : '/mo'}',
                  textAlign: TextAlign.center,
                  style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
                ),
              if (hasPlaySubscription) ...[
                const SizedBox(height: JKBMSRTokens.space8),
                Text(
                  'You already have a Google Play subscription on this account. Choosing another '
                  'plan changes it, and Google Play prorates the difference.',
                  style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
                ),
              ],
            ],
            if (state.message != null) ...[
              const SizedBox(height: JKBMSRTokens.space12),
              _statusBanner(colors, state),
            ],
            const SizedBox(height: JKBMSRTokens.space16),
            OutlinedButton.icon(
              onPressed: () => _launch(Uri.parse(CloudSubscriptionBilling.playSubscriptionsUrl)),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Manage in Google Play'),
            ),
            const SizedBox(height: JKBMSRTokens.space4),
            Text(
              'Plans are billed by Google Play. Cancel or change one in Play; the gateway keeps its '
              'current interval until the new plan is active.',
              style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _periodToggle(dynamic colors, bool busy) {
    Widget option(String label, bool annual) {
      final active = _annual == annual;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(JKBMSRTokens.radius8),
          onTap: busy ? null : () => _setPeriod(annual),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: JKBMSRTokens.space8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? colors.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(JKBMSRTokens.radius8),
            ),
            child: Text(
              label,
              style: JKBMSRTypography.bodySecondary.copyWith(
                color: active ? colors.onAccent : colors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(JKBMSRTokens.space4),
      decoration: BoxDecoration(
        color: colors.inset,
        borderRadius: BorderRadius.circular(JKBMSRTokens.radius12),
        border: Border.all(color: colors.line),
      ),
      child: Row(children: [option('Monthly', false), option('Annual', true)]),
    );
  }

  Widget _tierCard(dynamic colors, CloudPlayTier tier, bool busy) {
    final offer = _offerFor(tier);
    final selected = offer != null && _selectedKey == _offerKey(offer);
    final annualOnlyHere = offer == null && !_annual && !tier.monthlyAvailable;
    return InkWell(
      borderRadius: BorderRadius.circular(JKBMSRTokens.radius12),
      onTap: offer == null || busy ? null : () => setState(() => _selectedKey = _offerKey(offer)),
      child: Container(
        padding: const EdgeInsets.all(JKBMSRTokens.space12),
        decoration: BoxDecoration(
          color: colors.panel,
          borderRadius: BorderRadius.circular(JKBMSRTokens.radius12),
          border: Border.all(
            color: selected ? colors.accent : colors.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: selected ? colors.accent : colors.textMuted,
            ),
            const SizedBox(width: JKBMSRTokens.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tier.label,
                    style: JKBMSRTypography.body.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Telemetry ${intervalLabel(tier.intervalSeconds)}',
                    style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            if (offer != null)
              Text(
                '${offer.price}${offer.isAnnual ? '/yr' : '/mo'}',
                style: JKBMSRTypography.body.copyWith(
                  color: selected ? colors.accent : colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              )
            else if (annualOnlyHere)
              Text(
                'Annual only',
                style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
              ),
          ],
        ),
      ),
    );
  }

  Widget _unavailableCard(dynamic colors) {
    return Container(
      padding: const EdgeInsets.all(JKBMSRTokens.space16),
      decoration: BoxDecoration(
        color: colors.inset,
        borderRadius: BorderRadius.circular(JKBMSRTokens.radius12),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        children: [
          Icon(Icons.storefront_outlined, size: 36, color: colors.textMuted),
          const SizedBox(height: JKBMSRTokens.space8),
          Text(
            'Google Play plans are not available right now.',
            textAlign: TextAlign.center,
            style: JKBMSRTypography.cardHeading.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: JKBMSRTokens.space4),
          Text(
            'Make sure this app came from Google Play, you are signed in to a Play account and you '
            'are online, then try again.',
            textAlign: TextAlign.center,
            style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: JKBMSRTokens.space12),
          OutlinedButton(onPressed: _load, child: const Text('Try again')),
        ],
      ),
    );
  }

  Widget _statusBanner(dynamic colors, CloudPurchaseState state) {
    final isError = state.phase == CloudPurchasePhase.error;
    final isActive = state.phase == CloudPurchasePhase.activated;
    final Color tint = isError
        ? colors.critical
        : isActive
            ? colors.accent
            : colors.signal;
    final String? otherGatewayNote = isActive &&
            state.deviceId != null &&
            state.deviceId!.isNotEmpty &&
            state.deviceId != widget.deviceId
        ? 'This plan is linked to another gateway on your account.'
        : null;
    return Container(
      padding: const EdgeInsets.all(JKBMSRTokens.space12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(JKBMSRTokens.radius12),
        border: Border.all(color: tint.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.busy)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: tint),
            )
          else
            Icon(
              isError
                  ? Icons.error_outline_rounded
                  : isActive
                      ? Icons.check_circle_outline_rounded
                      : Icons.info_outline_rounded,
              size: 20,
              color: tint,
            ),
          const SizedBox(width: JKBMSRTokens.space8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.message!,
                  style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textPrimary),
                ),
                if (otherGatewayNote != null) ...[
                  const SizedBox(height: JKBMSRTokens.space4),
                  Text(
                    otherGatewayNote,
                    style: JKBMSRTypography.bodySecondary.copyWith(color: colors.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
