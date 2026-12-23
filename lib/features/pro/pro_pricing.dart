import 'package:intl/intl.dart';

import '../../core/billing/billing_service.dart';

/// Figures shown on the Pro screen, worked out from the prices Google Play
/// (or RevenueCat) reports for this user, so they are always correct for the
/// user's country and currency.
class ProPricing {
  ProPricing._();

  /// Whole percent saved by paying yearly instead of 12 × monthly, rounded
  /// down (never overstated). Null when it can't be worked out or is tiny.
  static int? savingsPercent(ProPlan monthly, ProPlan yearly) {
    if (monthly.priceMicros <= 0 || yearly.priceMicros <= 0) return null;
    if (monthly.currencyCode.isEmpty ||
        monthly.currencyCode != yearly.currencyCode) {
      return null;
    }
    final full = monthly.priceMicros * 12;
    if (yearly.priceMicros >= full) return null;
    final pct = ((full - yearly.priceMicros) * 100) ~/ full;
    return pct >= 5 ? pct : null;
  }

  /// The yearly price spread over 12 months, e.g. "₹58" or "$1.67".
  static String? perMonth(ProPlan yearly) {
    if (yearly.priceMicros <= 0 || yearly.currencyCode.isEmpty) return null;
    final v = yearly.priceMicros / 12 / 1000000;
    try {
      return NumberFormat.simpleCurrency(
        locale: 'en',
        name: yearly.currencyCode,
        // Whole units once the amount is large enough (₹58, not ₹58.25).
        decimalDigits: v >= 20 ? 0 : 2,
      ).format(v);
    } catch (_) {
      return null;
    }
  }

  /// Google Play's formatted price without a zero fraction: "₹699.00" →
  /// "₹699"; "$19.99" stays as it is.
  static String shortPrice(String formatted) =>
      formatted.replaceFirst(RegExp(r'[.,]00(?=\D*$)'), '');

  static final _iso = RegExp(r'^P(\d+)([DWMY])$');

  /// Length of an ISO 8601 period in days (a month counts as 30), or null.
  static int? days(String? iso) {
    final m = _iso.firstMatch(iso ?? '');
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    return switch (m.group(2)) {
      'D' => n,
      'W' => n * 7,
      'M' => n * 30,
      _ => n * 365,
    };
  }

  /// "7-day free trial", "1-month free trial", or null.
  static String? trialLabel(String? iso) {
    final m = _iso.firstMatch(iso ?? '');
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    return switch (m.group(2)) {
      'M' => '$n-month free trial',
      'Y' => '$n-year free trial',
      _ => '${days(iso)}-day free trial',
    };
  }

  /// Short trial length for buttons: "7-day", "1-month".
  static String? trialShort(String? iso) =>
      trialLabel(iso)?.replaceFirst(' free trial', '');

  /// "month", "year", … for a billing period.
  static String periodWord(String iso) => switch (iso) {
        'P1M' => 'month',
        'P1Y' || 'P12M' => 'year',
        'P1W' || 'P7D' => 'week',
        'P3M' => '3 months',
        'P6M' => '6 months',
        _ => 'period',
      };

  /// "every month", "every year", … for renewal wording.
  static String everyPeriod(String iso) => switch (iso) {
        'P1M' => 'every month',
        'P1Y' || 'P12M' => 'every year',
        'P1W' || 'P7D' => 'every week',
        'P3M' => 'every 3 months',
        'P6M' => 'every 6 months',
        _ => 'at the end of each period',
      };

  /// When a free trial that starts [now] ends, e.g. "11 Dec 2026".
  /// Uses exact calendar months/years for `M`/`Y` periods (clamping to month end).
  static String? trialEnd(String? iso, DateTime now) {
    final m = _iso.firstMatch(iso ?? '');
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    final unit = m.group(2);
    final DateTime end;
    if (unit == 'M') {
      final targetMonth = now.month + n;
      final year = now.year + (targetMonth - 1) ~/ 12;
      final month = ((targetMonth - 1) % 12) + 1;
      final lastDay = DateTime(year, month + 1, 0).day;
      end = DateTime(year, month, now.day > lastDay ? lastDay : now.day);
    } else if (unit == 'Y') {
      final year = now.year + n;
      final lastDay = DateTime(year, now.month + 1, 0).day;
      end = DateTime(year, now.month, now.day > lastDay ? lastDay : now.day);
    } else {
      final d = days(iso);
      if (d == null) return null;
      end = now.add(Duration(days: d));
    }
    return DateFormat('d MMM y', 'en_US').format(end);
  }
}
