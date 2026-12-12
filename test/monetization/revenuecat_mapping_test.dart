import 'package:document_shrinking/core/billing/revenuecat_billing_service.dart';
import 'package:document_shrinking/features/pro/pro_pricing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

const _ctx = PresentedOfferingContext('default', null, null);

PricingPhase _phase(String iso, PeriodUnit unit, int value, int micros,
        String formatted, String currency) =>
    PricingPhase(Period(unit, value, iso), RecurrenceMode.infiniteRecurring,
        null, Price(formatted, micros, currency), null);

SubscriptionOption _option(String id, String productId,
        {required bool base, required PricingPhase full, PricingPhase? free}) =>
    SubscriptionOption(
        id,
        productId,
        'snapspec_pro',
        [if (free != null) free, full],
        const [],
        base,
        full.billingPeriod,
        false,
        full,
        free,
        null,
        _ctx,
        null);

Package _package(String id, PackageType type, String productId,
    {required PricingPhase full, PricingPhase? trial}) {
  final base =
      _option(productId.split(':').last, productId, base: true, full: full);
  final offer = trial == null
      ? null
      : _option('${productId.split(':').last}:yearly-trial', productId,
          base: false, full: full, free: trial);
  return Package(
      id,
      type,
      StoreProduct(
          productId,
          'SnapSpec Pro',
          'SnapSpec Pro',
          full.price.amountMicros / 1000000,
          full.price.formatted,
          full.price.currencyCode,
          defaultOption: offer ?? base,
          subscriptionOptions: [base, if (offer != null) offer],
          subscriptionPeriod: full.billingPeriod!.iso8601),
      _ctx);
}

void main() {
  final yearlyFull =
      _phase('P1Y', PeriodUnit.year, 1, 699000000, '₹699.00', 'INR');
  final monthlyFull =
      _phase('P1M', PeriodUnit.month, 1, 99000000, '₹99.00', 'INR');
  const trial = PricingPhase(Period(PeriodUnit.day, 7, 'P7D'),
      RecurrenceMode.finiteRecurring, 1, Price('Free', 0, 'INR'), null);

  test('yearly package with a trial offer → yearly plan with the trial', () {
    final p = RevenueCatBillingService.planFrom(
        _package(r'$rc_annual', PackageType.annual, 'snapspec_pro:yearly',
            full: yearlyFull, trial: trial),
        highlight: 'yearly')!;
    expect(p.basePlanId, 'yearly');
    expect(p.isYearly, isTrue);
    expect(p.price, '₹699.00');
    expect(p.priceMicros, 699000000);
    expect(p.currencyCode, 'INR');
    expect(p.period, 'P1Y');
    expect(p.freeTrialPeriod, 'P7D');
    expect(p.autoRenews, isTrue);
    expect(p.highlight, isTrue);
    expect(p.native, isA<Package>());
  });

  test('no trial when the user is not eligible (default = base plan)', () {
    final p = RevenueCatBillingService.planFrom(_package(
        r'$rc_annual', PackageType.annual, 'snapspec_pro:yearly',
        full: yearlyFull))!;
    expect(p.freeTrialPeriod, isNull);
    expect(p.highlight, isFalse);
  });

  test('monthly package → monthly plan; savings and per-month work', () {
    final m = RevenueCatBillingService.planFrom(
        _package(r'$rc_monthly', PackageType.monthly, 'snapspec_pro:monthly',
            full: monthlyFull),
        highlight: 'yearly')!;
    final y = RevenueCatBillingService.planFrom(_package(
        r'$rc_annual', PackageType.annual, 'snapspec_pro:yearly',
        full: yearlyFull, trial: trial))!;
    expect(m.basePlanId, 'monthly');
    expect(m.isMonthly, isTrue);
    expect(m.highlight, isFalse);
    expect(ProPricing.savingsPercent(m, y), 41);
    expect(ProPricing.perMonth(y), '₹58');
  });

  test('highlight can name the package or the plan', () {
    final pkg = _package(
        r'$rc_monthly', PackageType.monthly, 'snapspec_pro:monthly',
        full: monthlyFull);
    expect(
        RevenueCatBillingService.planFrom(pkg, highlight: 'Monthly')!.highlight,
        isTrue);
    expect(
        RevenueCatBillingService.planFrom(pkg, highlight: r'$rc_monthly')!
            .highlight,
        isTrue);
  });
}
