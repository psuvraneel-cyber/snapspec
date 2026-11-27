import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/billing/billing_service.dart';
import '../../core/billing/pro_controller.dart';
import '../../core/legal.dart';
import '../../core/monetization/allowance.dart';
import '../../core/monetization/entitlement.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_header.dart';

/// Google Play's page for managing (and cancelling) the subscription.
const String manageSubscriptionUrl =
    'https://play.google.com/store/account/subscriptions'
    '?sku=$proProductId&package=com.suvraneel.snapspec';

/// What SnapSpec Pro gives, the plans on sale and "Restore purchases".
class ProScreen extends ConsumerStatefulWidget {
  const ProScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const ProScreen()));

  @override
  ConsumerState<ProScreen> createState() => _ProScreenState();
}

class _ProScreenState extends ConsumerState<ProScreen> {
  late Future<List<ProPlan>> _plans;
  // Kept here: `ref` can't be used in dispose().
  late final ProController _pro = ref.read(proControllerProvider);
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _plans = _pro.plans();
    _pro.lastUpdate.addListener(_onUpdate);
  }

  @override
  void dispose() {
    _pro.lastUpdate.removeListener(_onUpdate);
    super.dispose();
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

  void _onUpdate() {
    final u = _pro.lastUpdate.value;
    if (!mounted || u == null) return;
    switch (u.state) {
      case PurchaseState.pending:
        _snack('Waiting for Google Play to confirm your payment…');
      case PurchaseState.active:
        setState(() => _working = false);
        _snack('Welcome to SnapSpec Pro. Ads are gone.');
      case PurchaseState.cancelled:
        setState(() => _working = false);
      case PurchaseState.failed:
        setState(() => _working = false);
        _snack(u.message == null || u.message!.isEmpty
            ? 'The purchase did not go through. Nothing was charged.'
            : 'The purchase did not go through: ${u.message}');
    }
  }

  Future<void> _buy(ProPlan p) async {
    setState(() => _working = true);
    final ok = await _pro.buy(p);
    if (!ok && mounted) {
      setState(() => _working = false);
      _snack(
          'Google Play could not open. Check your connection and try again.');
    }
  }

  Future<void> _restore() async {
    setState(() => _working = true);
    await _pro.refresh();
    if (!mounted) return;
    setState(() => _working = false);
    _snack(ref.read(isProProvider)
        ? 'SnapSpec Pro is active on this phone.'
        : 'No SnapSpec Pro purchase was found for the Google account on '
            'this phone, or Google Play could not be reached.');
  }

  static String planName(ProPlan p) => switch (p.basePlanId) {
        'monthly' => 'Monthly',
        'yearly' => 'Yearly',
        'week-pass' => '7-day pass',
        _ => _period(p.period).$1,
      };

  /// (name, "per …" text) for an ISO 8601 period.
  static (String, String) _period(String iso) => switch (iso) {
        'P1M' => ('Monthly', 'a month'),
        'P1Y' => ('Yearly', 'a year'),
        'P1W' || 'P7D' => ('7-day pass', 'for 7 days'),
        'P3M' => ('Every 3 months', 'every 3 months'),
        'P6M' => ('Every 6 months', 'every 6 months'),
        _ => ('Pro', ''),
      };

  static String priceLine(ProPlan p) {
    final per = _period(p.period).$2;
    return per.isEmpty ? p.price : '${p.price} $per';
  }

  static String renewLine(ProPlan p) => p.autoRenews
      ? 'Renews automatically until you cancel in Google Play.'
      : 'One payment. Does not renew.';

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isPro = ref.watch(isProProvider);
    final limit = AllowanceNotifier.monthlyFreeUses;

    Widget benefit(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: c.primary),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: AppText.bodyStrong.copyWith(color: c.ink)),
                    Text(body, style: AppText.body.copyWith(color: c.mutedInk)),
                  ],
                ),
              ),
            ],
          ),
        );

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: const SnapAppBar(title: 'SnapSpec Pro'),
      body: ListView(
        padding: const EdgeInsets.all(Space.xl),
        children: [
          benefit(Icons.block, 'No ads at all',
              'No ads while your files are made, and no banners.'),
          benefit(
              Icons.workspace_premium_outlined,
              'Every premium tool',
              'Remove background, passport photos, Fill & sign, Redact, '
                  'Watermark, Unlock, Organise pages and Extract text, with '
                  'no ad first.'),
          benefit(
              Icons.all_inclusive,
              'No monthly limit',
              'Free tools have $limit uses a month without ads; Pro has no '
                  'limit.'),
          benefit(Icons.wifi_off_rounded, 'Works offline',
              'Everything works without the internet.'),
          benefit(
              Icons.privacy_tip_outlined,
              'No ad tracking',
              'Google\'s ad service is not started, so no advertising ID is '
                  'used. Your files stay on your phone, as always.'),
          const SizedBox(height: Space.lg),
          if (isPro) ...[
            Text('You have SnapSpec Pro. Thank you!',
                style: AppText.section.copyWith(color: c.ink)),
            const SizedBox(height: Space.md),
            OutlinedButton(
              onPressed: () => Legal.open(context, manageSubscriptionUrl),
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              child: const Text('Manage or cancel in Google Play'),
            ),
          ] else
            FutureBuilder<List<ProPlan>>(
              future: _plans,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(Space.xl),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final plans = snap.data ?? const [];
                if (plans.isEmpty) {
                  return Text(
                    'SnapSpec Pro can\'t be bought right now. Make sure you are '
                    'online and the Google Play Store is installed and signed '
                    'in, then open this page again.',
                    style: AppText.body.copyWith(color: c.mutedInk),
                  );
                }
                const order = ['monthly', 'yearly', 'week-pass'];
                final sorted = [...plans]..sort((a, b) {
                    int i(ProPlan p) {
                      final k = order.indexOf(p.basePlanId);
                      return k < 0 ? order.length : k;
                    }

                    return i(a).compareTo(i(b));
                  });
                return Column(
                  children: [
                    for (final p in sorted)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.md),
                        child: _PlanCard(
                          name: planName(p),
                          price: priceLine(p),
                          note: renewLine(p),
                          onTap: _working ? null : () => _buy(p),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: Space.sm),
          TextButton(
            onPressed: _working ? null : _restore,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Restore purchases'),
          ),
          const SizedBox(height: Space.md),
          Text(
            'Payment is made to Google Play with your Google account. Monthly '
            'and yearly plans renew automatically until you cancel; you can '
            'cancel any time in Google Play (Payments & subscriptions) and keep '
            'Pro until the end of the period you paid for. The 7-day pass is '
            'one payment and does not renew. SnapSpec never sees your payment '
            'details.',
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.md,
            children: [
              TextButton(
                onPressed: () => Legal.open(context, Legal.termsUrl),
                child: const Text('Terms'),
              ),
              TextButton(
                onPressed: () => Legal.open(context, Legal.privacyUrl),
                child: const Text('Privacy policy'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final String name;
  final String price;
  final String note;
  final VoidCallback? onTap;

  const _PlanCard({
    required this.name,
    required this.price,
    required this.note,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.lgAll,
        side: BorderSide(color: c.border, width: c.borderWidth),
      ),
      child: InkWell(
        borderRadius: Radii.lgAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: AppText.bodyStrong.copyWith(color: c.ink)),
                    const SizedBox(height: Space.xs),
                    Text(price,
                        style: AppText.section.copyWith(color: c.primary)),
                    const SizedBox(height: Space.xs),
                    Text(note,
                        style: AppText.caption.copyWith(color: c.mutedInk)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.mutedInk),
            ],
          ),
        ),
      ),
    );
  }
}
