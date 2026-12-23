import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'billing_service.dart';

/// RevenueCat's public Android SDK key, passed at build time
/// (`--dart-define-from-file=config/revenuecat.json`). Public keys are meant
/// to ship inside the app; they can only read offerings and make purchases.
const String kRevenueCatAndroidKey =
    String.fromEnvironment('REVENUECAT_ANDROID_KEY');

/// SnapSpec Pro bought through Google Play, with RevenueCat checking the
/// purchase and serving the plans.
///
/// The plans come from the RevenueCat offering marked "current" (`default`),
/// so prices, trials and which plan is recommended can be changed from the
/// RevenueCat dashboard without an app update:
///   * packages `$rc_annual` and `$rc_monthly` → Play base plans `yearly` and
///     `monthly` of subscription `snapspec_pro`;
///   * offering metadata `{"highlight": "yearly"}` picks the recommended plan;
///   * entitlement `pro` means the user has SnapSpec Pro.
///
/// Users stay anonymous: RevenueCat makes up a random user id. No account,
/// email or file ever reaches it.
class RevenueCatBillingService implements BillingService {
  static const String entitlementId = 'pro';

  final String apiKey;
  final _updates = StreamController<PurchaseUpdate>.broadcast();
  Future<bool>? _ready;
  bool _wasPro = false;

  RevenueCatBillingService(this.apiKey);

  @override
  Stream<PurchaseUpdate> get updates => _updates.stream;

  Future<bool> _configure() => _ready ??= () async {
        try {
          await Purchases.setLogLevel(
              kDebugMode ? LogLevel.debug : LogLevel.warn);
          await Purchases.configure(PurchasesConfiguration(apiKey));
          Purchases.addCustomerInfoUpdateListener(_onCustomerInfo);
          return true;
        } catch (_) {
          _ready = null; // try again next time
          return false;
        }
      }();

  /// Purchases finished outside a buy() call (a pending payment that went
  /// through, a purchase made on another phone with the same account).
  void _onCustomerInfo(CustomerInfo info) {
    final pro = isPro(info);
    if (pro && !_wasPro && !_updates.isClosed) {
      _updates.add(const PurchaseUpdate(PurchaseState.active));
    }
    _wasPro = pro;
  }

  static bool isPro(CustomerInfo info) =>
      info.entitlements.active.containsKey(entitlementId);

  @override
  Future<List<ProPlan>> plans() async {
    if (!await _configure()) return const [];
    try {
      final offering = (await Purchases.getOfferings()).current;
      if (offering == null) return const [];
      final highlight = offering.metadata['highlight']?.toString();
      return [
        for (final p in offering.availablePackages)
          if (planFrom(p, highlight: highlight) case final plan?) plan,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Turns a RevenueCat package into a [ProPlan], or null for a package that
  /// isn't a subscription.
  @visibleForTesting
  static ProPlan? planFrom(Package p, {String? highlight}) {
    final s = p.storeProduct;
    final options = s.subscriptionOptions ?? const <SubscriptionOption>[];
    final base = options.where((o) => o.isBasePlan).firstOrNull;
    // RevenueCat's default option is the one a purchase uses: the free-trial
    // offer when this user can still get it, otherwise the base plan.
    final chosen = s.defaultOption ?? base;
    final full = chosen?.fullPricePhase ?? base?.fullPricePhase;
    final period = full?.billingPeriod?.iso8601 ?? s.subscriptionPeriod;
    if (period == null || period.isEmpty) return null;

    // Play product ids look like "snapspec_pro:yearly".
    final colon = s.identifier.indexOf(':');
    final basePlanId = switch (p.packageType) {
      PackageType.annual => 'yearly',
      PackageType.monthly => 'monthly',
      _ => colon >= 0 ? s.identifier.substring(colon + 1) : p.identifier,
    };

    final h = highlight?.trim().toLowerCase();
    return ProPlan(
      basePlanId: basePlanId,
      price: full?.price.formatted ?? s.priceString,
      priceMicros: full?.price.amountMicros ?? (s.price * 1000000).round(),
      currencyCode: full?.price.currencyCode ?? s.currencyCode,
      period: period,
      autoRenews: !(chosen?.isPrepaid ?? false),
      freeTrialPeriod: chosen?.freePhase?.billingPeriod?.iso8601,
      highlight: h != null &&
          h.isNotEmpty &&
          (h == basePlanId || h == p.identifier.toLowerCase()),
      native: p,
    );
  }

  @override
  Future<bool> buy(ProPlan plan) async {
    final pkg = plan.native;
    if (pkg is! Package || !await _configure()) return false;
    unawaited(_purchase(pkg));
    return true;
  }

  Future<void> _purchase(Package pkg) async {
    PurchaseUpdate update;
    try {
      final r = await Purchases.purchase(PurchaseParams.package(pkg));
      final pro = isPro(r.customerInfo);
      _wasPro = _wasPro || pro;
      update =
          PurchaseUpdate(pro ? PurchaseState.active : PurchaseState.pending);
    } on PlatformException catch (e) {
      update = switch (PurchasesErrorHelper.getErrorCode(e)) {
        PurchasesErrorCode.purchaseCancelledError =>
          const PurchaseUpdate(PurchaseState.cancelled),
        PurchasesErrorCode.paymentPendingError =>
          const PurchaseUpdate(PurchaseState.pending),
        PurchasesErrorCode.productAlreadyPurchasedError =>
          await _verifyExistingPurchase(),
        PurchasesErrorCode.networkError => const PurchaseUpdate(
            PurchaseState.failed,
            'no internet connection. Nothing was charged.'),
        _ => PurchaseUpdate(PurchaseState.failed, e.message),
      };
    } catch (e) {
      update = PurchaseUpdate(PurchaseState.failed, '$e');
    }
    if (!_updates.isClosed) _updates.add(update);
  }

  Future<PurchaseUpdate> _verifyExistingPurchase() async {
    try {
      final pro = isPro(await Purchases.restorePurchases());
      _wasPro = _wasPro || pro;
      return pro
          ? const PurchaseUpdate(PurchaseState.active)
          : const PurchaseUpdate(
              PurchaseState.failed,
              'this Google account already owns a subscription that could not '
              'be verified yet. Try Restore purchases.',
            );
    } catch (e) {
      return PurchaseUpdate(PurchaseState.failed, '$e');
    }
  }

  @override
  Future<bool?> hasActivePro() async {
    if (!await _configure()) return null;
    try {
      final pro = isPro(await Purchases.getCustomerInfo());
      _wasPro = pro;
      return pro;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool?> restore() async {
    if (!await _configure()) return null;
    try {
      final pro = isPro(await Purchases.restorePurchases());
      _wasPro = pro;
      return pro;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    if (_ready != null) {
      Purchases.removeCustomerInfoUpdateListener(_onCustomerInfo);
    }
    _updates.close();
  }
}
