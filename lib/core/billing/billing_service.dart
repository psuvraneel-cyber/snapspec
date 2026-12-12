import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// The Google Play subscription that is SnapSpec Pro. Its base plans are set
/// up in Play Console: `monthly` and `yearly` (auto-renewing). The yearly
/// plan can carry a free-trial offer.
const String proProductId = 'snapspec_pro';

/// One way to buy Pro, with the price Google Play shows for this user.
class ProPlan {
  final String basePlanId;

  /// Google Play's formatted local price of one renewal, e.g. "₹699.00".
  final String price;

  /// The same price in millionths of [currencyCode] (699000000 = 699.00).
  final int priceMicros;

  /// ISO 4217 code, e.g. "INR", "USD".
  final String currencyCode;

  /// ISO 8601 period of one payment, for example `P1M`, `P1Y`.
  final String period;

  final bool autoRenews;

  /// Length of the free trial this user can get on this plan (ISO 8601,
  /// e.g. `P7D`), or null. Google Play only offers trials to people who
  /// haven't had one.
  final String? freeTrialPeriod;

  /// Shown as the recommended plan (RevenueCat can set this remotely).
  final bool highlight;

  /// The store's own product object (null in tests).
  final Object? native;

  const ProPlan({
    required this.basePlanId,
    required this.price,
    required this.period,
    required this.autoRenews,
    this.priceMicros = 0,
    this.currencyCode = '',
    this.freeTrialPeriod,
    this.highlight = false,
    this.native,
  });

  bool get isYearly =>
      period == 'P1Y' || period == 'P12M' || basePlanId == 'yearly';
  bool get isMonthly => period == 'P1M' || basePlanId == 'monthly';
}

enum PurchaseState { pending, active, cancelled, failed }

/// A change Google Play reported for the Pro subscription.
class PurchaseUpdate {
  final PurchaseState state;
  final String? message;
  const PurchaseUpdate(this.state, [this.message]);

  @override
  bool operator ==(Object other) =>
      other is PurchaseUpdate &&
      other.state == state &&
      other.message == message;

  @override
  int get hashCode => Object.hash(state, message);
}

abstract class BillingService {
  /// Purchases reported by Google Play, including ones that finish while
  /// the app was closed (delivered at the next launch).
  Stream<PurchaseUpdate> get updates;

  /// The plans on sale, or an empty list when Google Play can't be reached.
  Future<List<ProPlan>> plans();

  /// Opens Google Play's purchase sheet. The result arrives on [updates].
  /// Returns false when the sheet could not be opened.
  Future<bool> buy(ProPlan plan);

  /// Whether this Google account owns an active Pro subscription right now.
  /// Null when Google Play could not be asked (offline, no Play Store).
  Future<bool?> hasActivePro();

  /// Asks the store to find earlier purchases for this Google account
  /// ("Restore purchases"). Same answer as [hasActivePro].
  Future<bool?> restore();

  void dispose();
}

/// Google Play Billing through the `in_app_purchase` plugin.
class PlayBillingService implements BillingService {
  final _updates = StreamController<PurchaseUpdate>.broadcast();
  StreamSubscription<List<PurchaseDetails>>? _sub;

  /// Billing exists only on Android; elsewhere (tests on the desktop host)
  /// this service quietly does nothing.
  static bool get _supported => !kIsWeb && Platform.isAndroid;

  InAppPurchase get _iap => InAppPurchase.instance;

  PlayBillingService() {
    if (!_supported) return;
    try {
      _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
    } catch (_) {}
  }

  @override
  Stream<PurchaseUpdate> get updates => _updates.stream;

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list.where((p) => p.productID == proProductId)) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _updates.add(const PurchaseUpdate(PurchaseState.pending));
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _acknowledge(p);
          _updates.add(const PurchaseUpdate(PurchaseState.active));
        case PurchaseStatus.canceled:
          _updates.add(const PurchaseUpdate(PurchaseState.cancelled));
        case PurchaseStatus.error:
          _updates.add(PurchaseUpdate(PurchaseState.failed, p.error?.message));
      }
    }
  }

  /// Google Play refunds purchases that are not acknowledged within 3 days.
  Future<void> _acknowledge(PurchaseDetails p) async {
    if (!p.pendingCompletePurchase) return;
    try {
      await _iap.completePurchase(p);
    } catch (_) {
      // Retried at the next launch, when Google Play reports it again.
    }
  }

  @override
  Future<List<ProPlan>> plans() async {
    if (!_supported) return const [];
    try {
      if (!await _iap.isAvailable()) return const [];
      final r = await _iap.queryProductDetails({proProductId});
      // Each base plan, and each offer on it, comes as its own entry. Keep
      // the base plan's price, and a free-trial offer when the user is
      // eligible for one (Google Play only returns eligible offers).
      final base = <String, (GooglePlayProductDetails, PricingPhaseWrapper)>{};
      final trial = <String, (GooglePlayProductDetails, String)>{};
      for (final d in r.productDetails.whereType<GooglePlayProductDetails>()) {
        final i = d.subscriptionIndex;
        final offers = d.productDetails.subscriptionOfferDetails;
        if (i == null || offers == null || i >= offers.length) continue;
        final offer = offers[i];
        if (offer.pricingPhases.isEmpty) continue;
        if (offer.offerId == null) {
          base[offer.basePlanId] = (d, offer.pricingPhases.last);
        } else {
          final first = offer.pricingPhases.first;
          if (first.priceAmountMicros == 0 && offer.pricingPhases.length > 1) {
            trial.putIfAbsent(offer.basePlanId, () => (d, first.billingPeriod));
          }
        }
      }
      return [
        for (final e in base.entries)
          ProPlan(
            basePlanId: e.key,
            price: e.value.$2.formattedPrice,
            priceMicros: e.value.$2.priceAmountMicros,
            currencyCode: e.value.$2.priceCurrencyCode,
            period: e.value.$2.billingPeriod,
            autoRenews:
                e.value.$2.recurrenceMode == RecurrenceMode.infiniteRecurring,
            freeTrialPeriod: trial[e.key]?.$2,
            // Buying through the trial offer starts the trial.
            native: trial[e.key]?.$1 ?? e.value.$1,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> buy(ProPlan plan) async {
    final d = plan.native;
    if (!_supported || d is! GooglePlayProductDetails) return false;
    try {
      return await _iap.buyNonConsumable(
          purchaseParam: GooglePlayPurchaseParam(
              productDetails: d, offerToken: d.offerToken));
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool?> restore() => hasActivePro();

  @override
  Future<bool?> hasActivePro() async {
    if (!_supported) return null;
    try {
      if (!await _iap.isAvailable()) return null;
      final r = await _iap
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
          .queryPastPurchases();
      if (r.error != null) return null;
      var active = false;
      for (final p in r.pastPurchases) {
        if (p.productID != proProductId) continue;
        if (p.billingClientPurchase.purchaseState !=
            PurchaseStateWrapper.purchased) {
          continue;
        }
        active = true;
        await _acknowledge(p);
      }
      return active;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _updates.close();
  }
}

/// Billing for tests and previews.
class FakeBillingService implements BillingService {
  bool? active;
  List<ProPlan> available;
  final _updates = StreamController<PurchaseUpdate>.broadcast();
  final List<ProPlan> bought = [];

  FakeBillingService({this.active = false, this.available = const []});

  void emit(PurchaseUpdate u) => _updates.add(u);

  @override
  Stream<PurchaseUpdate> get updates => _updates.stream;

  @override
  Future<List<ProPlan>> plans() async => available;

  @override
  Future<bool> buy(ProPlan plan) async {
    bought.add(plan);
    return true;
  }

  @override
  Future<bool?> hasActivePro() async => active;

  @override
  Future<bool?> restore() async => active;

  @override
  void dispose() => _updates.close();
}

/// Shows the Pro screen with sample Indian prices on a build that isn't
/// installed from Google Play (`--dart-define=SNAPSPEC_DEMO_PLANS=true`).
/// Nothing can be bought.
const bool kDemoPlans = bool.fromEnvironment('SNAPSPEC_DEMO_PLANS');

const demoPlans = [
  ProPlan(
    basePlanId: 'yearly',
    price: '₹699.00',
    priceMicros: 699000000,
    currencyCode: 'INR',
    period: 'P1Y',
    autoRenews: true,
    freeTrialPeriod: 'P7D',
  ),
  ProPlan(
    basePlanId: 'monthly',
    price: '₹99.00',
    priceMicros: 99000000,
    currencyCode: 'INR',
    period: 'P1M',
    autoRenews: true,
  ),
];

class DemoBillingService extends FakeBillingService {
  DemoBillingService() : super(active: null, available: demoPlans);

  @override
  Future<bool> buy(ProPlan plan) async {
    emit(const PurchaseUpdate(
        PurchaseState.failed,
        'this is a demo build. Buying works in the version installed from '
        'Google Play.'));
    return true;
  }
}

/// No billing at all: never Pro, nothing on sale. The default, so tests and
/// previews never touch the Play Store plugin; main() overrides it with
/// [PlayBillingService].
class NoBillingService implements BillingService {
  @override
  Stream<PurchaseUpdate> get updates => const Stream.empty();
  @override
  Future<List<ProPlan>> plans() async => const [];
  @override
  Future<bool> buy(ProPlan plan) async => false;
  @override
  Future<bool?> hasActivePro() async => null;

  @override
  Future<bool?> restore() async => null;
  @override
  void dispose() {}
}

final billingServiceProvider =
    Provider<BillingService>((ref) => NoBillingService());
