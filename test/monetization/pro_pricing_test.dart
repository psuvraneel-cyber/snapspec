import 'package:document_shrinking/core/billing/billing_service.dart';
import 'package:document_shrinking/features/pro/pro_pricing.dart';
import 'package:flutter_test/flutter_test.dart';

ProPlan _plan(
        String id, String price, int micros, String currency, String period,
        {String? trial}) =>
    ProPlan(
      basePlanId: id,
      price: price,
      priceMicros: micros,
      currencyCode: currency,
      period: period,
      autoRenews: true,
      freeTrialPeriod: trial,
    );

void main() {
  final usdMonthly = _plan('monthly', r'$2.99', 2990000, 'USD', 'P1M');
  final usdYearly = _plan('yearly', r'$19.99', 19990000, 'USD', 'P1Y');
  final inrMonthly = _plan('monthly', '₹99.00', 99000000, 'INR', 'P1M');
  final inrYearly =
      _plan('yearly', '₹699.00', 699000000, 'INR', 'P1Y', trial: 'P7D');

  group('savingsPercent', () {
    test('US: \$2.99 a month vs \$19.99 a year saves 44%', () {
      expect(ProPricing.savingsPercent(usdMonthly, usdYearly), 44);
    });
    test('India: ₹99 a month vs ₹699 a year saves 41%', () {
      expect(ProPricing.savingsPercent(inrMonthly, inrYearly), 41);
    });
    test('rounds down, never overstates', () {
      // 12 × 100 = 1200; 1200 - 1000 = 200 → 16.67% → 16.
      final m = _plan('monthly', '100', 100000000, 'INR', 'P1M');
      final y = _plan('yearly', '1000', 1000000000, 'INR', 'P1Y');
      expect(ProPricing.savingsPercent(m, y), 16);
    });
    test('no badge when it can\'t be worked out or is no saving', () {
      expect(ProPricing.savingsPercent(usdMonthly, inrYearly), isNull,
          reason: 'different currencies');
      expect(
          ProPricing.savingsPercent(
              inrMonthly, _plan('yearly', '₹1188', 1188000000, 'INR', 'P1Y')),
          isNull);
      expect(
          ProPricing.savingsPercent(
              inrMonthly, _plan('yearly', '₹1150', 1150000000, 'INR', 'P1Y')),
          isNull,
          reason: 'under 5% is not worth a badge');
      expect(
          ProPricing.savingsPercent(
              const ProPlan(
                  basePlanId: 'monthly',
                  price: '₹99',
                  period: 'P1M',
                  autoRenews: true),
              inrYearly),
          isNull,
          reason: 'no micros from the store');
    });
  });

  group('perMonth', () {
    test('India: ₹699 a year is "₹58" a month (whole rupees)', () {
      expect(ProPricing.perMonth(inrYearly), '₹58');
    });
    test('US: \$19.99 a year is "\$1.67" a month', () {
      expect(ProPricing.perMonth(usdYearly), r'$1.67');
    });
    test('null without a price in micros', () {
      expect(
          ProPricing.perMonth(const ProPlan(
              basePlanId: 'yearly',
              price: '₹699',
              period: 'P1Y',
              autoRenews: true)),
          isNull);
    });
  });

  test('shortPrice drops a zero fraction only', () {
    expect(ProPricing.shortPrice('₹699.00'), '₹699');
    expect(ProPricing.shortPrice(r'$19.99'), r'$19.99');
    expect(ProPricing.shortPrice(r'US$2.00'), r'US$2');
    expect(ProPricing.shortPrice('1.299,00 €'), '1.299 €');
  });

  test('periods: days, trial labels, renewal words', () {
    expect(ProPricing.days('P7D'), 7);
    expect(ProPricing.days('P1W'), 7);
    expect(ProPricing.days('P1M'), 30);
    expect(ProPricing.days('P1Y'), 365);
    expect(ProPricing.days(null), isNull);
    expect(ProPricing.days('soon'), isNull);
    expect(ProPricing.trialLabel('P7D'), '7-day free trial');
    expect(ProPricing.trialLabel('P2W'), '14-day free trial');
    expect(ProPricing.trialLabel('P1M'), '1-month free trial');
    expect(ProPricing.trialLabel(null), isNull);
    expect(ProPricing.trialShort('P7D'), '7-day');
    expect(ProPricing.periodWord('P1M'), 'month');
    expect(ProPricing.periodWord('P1Y'), 'year');
    expect(ProPricing.everyPeriod('P1Y'), 'every year');
  });

  test('trialEnd is the date the first payment is taken', () {
    expect(
        ProPricing.trialEnd('P7D', DateTime(2026, 12, 4, 15)), '11 Dec 2026');
    expect(ProPricing.trialEnd('P7D', DateTime(2026, 12, 28)), '4 Jan 2027');
    expect(ProPricing.trialEnd(null, DateTime(2026, 12, 4)), isNull);
  });
}
