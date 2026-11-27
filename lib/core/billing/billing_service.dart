import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// The Google Play subscription that is SnapSpec Pro. Its base plans are set
/// up in Play Console: `monthly` and `yearly` (auto-renewing) and
/// `week-pass` (prepaid, 7 days, does not renew).
const String proProductId = 'snapspec_pro';

/// One way to buy Pro, with the price Google Play shows for this user.
class ProPlan {
  final String basePlanId;

  /// Google Play's formatted local price, for example "₹99.00".
  final String price;

  /// ISO 8601 period of one payment, for example `P1M`, `P1Y`, `P1W`.
  final String period;

  /// False for the prepaid week pass.
  final bool autoRenews;

  /// The store's own product object (null in tests).
  final Object? native;

  const ProPlan({
    required this.basePlanId,
    required this.price,
    required this.period,
    required this.autoRenews,
    this.native,
  });
}

enum PurchaseState { pending, active, cancelled, failed }

/// A change Google Play reported for the Pro subscription.
class PurchaseUpdate {
  final PurchaseState state;
  final String? message;
  const PurchaseUpdate(this.state, [this.message]);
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
      final out = <ProPlan>[];
      for (final d in r.productDetails.whereType<GooglePlayProductDetails>()) {
        final i = d.subscriptionIndex;
        final offers = d.productDetails.subscriptionOfferDetails;
        if (i == null || offers == null || i >= offers.length) continue;
        final offer = offers[i];
        // Base plans only; promotional offers are not used.
        if (offer.offerId != null || offer.pricingPhases.isEmpty) continue;
        final phase = offer.pricingPhases.last;
        out.add(ProPlan(
          basePlanId: offer.basePlanId,
          price: phase.formattedPrice,
          period: phase.billingPeriod,
          autoRenews: phase.recurrenceMode == RecurrenceMode.infiniteRecurring,
          native: d,
        ));
      }
      return out;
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
  void dispose() => _updates.close();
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
  void dispose() {}
}

final billingServiceProvider =
    Provider<BillingService>((ref) => NoBillingService());
