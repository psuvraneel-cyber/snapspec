import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/ads/ad_service.dart';
import '../../core/billing/billing_service.dart';
import '../../core/billing/pro_controller.dart';
import '../../core/legal.dart';
import '../../core/monetization/allowance.dart';
import '../../core/monetization/entitlement.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_header.dart';
import '../../core/widgets/responsive_layout.dart';
import 'pro_pricing.dart';

/// Google Play's page for managing (and cancelling) the subscription.
const String manageSubscriptionUrl =
    'https://play.google.com/store/account/subscriptions'
    '?sku=$proProductId&package=com.suvraneel.snapspec';

/// Why the Pro screen was opened.
enum ProReason {
  /// The monthly free uses just ran out (shown once a month).
  freeUsesUsed,

  /// "Get SnapSpec Pro" on a premium tool's "watch an ad" sheet.
  premiumTool,
}

/// How the user left the Pro screen (null: back button). Only returned when
/// it was opened with a [ProReason].
enum ProOutcome { continueWithAd, becamePro }

/// SnapSpec Pro: what it gives, the plans on sale (prices from Google Play,
/// or from RevenueCat once it is connected), and the required wording.
class ProScreen extends ConsumerStatefulWidget {
  final ProReason? reason;

  const ProScreen({super.key, this.reason});

  static Future<ProOutcome?> open(BuildContext context, {ProReason? reason}) =>
      Navigator.of(context).push<ProOutcome>(
          MaterialPageRoute(builder: (_) => ProScreen(reason: reason)));

  @override
  ConsumerState<ProScreen> createState() => _ProScreenState();
}

class _ProScreenState extends ConsumerState<ProScreen> {
  // Kept here: `ref` can't be used in dispose().
  late final ProController _pro = ref.read(proControllerProvider);
  List<ProPlan>? _plans;
  String? _selected;
  bool _working = false;
  bool _popped = false;
  bool _welcomed = false;

  @override
  void initState() {
    super.initState();
    _pro.listen();
    _pro.lastUpdate.addListener(_onUpdate);
    _load();
  }

  @override
  void dispose() {
    _pro.lastUpdate.removeListener(_onUpdate);
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _plans = null);
    final all = await _pro.plans();
    if (!mounted) return;
    setState(() {
      _plans = all;
      _selected = _hero?.basePlanId;
    });
  }

  ProPlan? get _yearly => _plans?.where((p) => p.isYearly).firstOrNull;
  ProPlan? get _monthly => _plans?.where((p) => p.isMonthly).firstOrNull;

  /// The recommended plan: the one marked remotely, else yearly.
  ProPlan? get _hero =>
      _plans?.where((p) => p.highlight).firstOrNull ??
      _yearly ??
      _plans?.firstOrNull;

  /// Plans shown, recommended first.
  List<ProPlan> get _shown {
    final hero = _hero;
    return [
      if (hero != null) hero,
      for (final p in [_yearly, _monthly])
        if (p != null && p != hero) p,
    ];
  }

  ProPlan? get _chosen =>
      _shown.where((p) => p.basePlanId == _selected).firstOrNull ??
      _shown.firstOrNull;

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

  void _onUpdate() {
    final u = _pro.lastUpdate.value;
    if (!mounted || u == null) return;
    switch (u.state) {
      case PurchaseState.pending:
        setState(() => _working = false);
        _snack('Waiting for Google Play to confirm your payment. Pro will turn '
            'on automatically once approved.');
      case PurchaseState.active:
        setState(() => _working = false);
        if (!_welcomed) {
          _welcomed = true;
          _snack('Welcome to SnapSpec Pro. Ads are gone.');
        }
        if (widget.reason != null && !_popped) {
          _popped = true;
          Navigator.of(context).pop(ProOutcome.becamePro);
        }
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
    ref.read(adServiceProvider).suppressNextAppOpen();
    setState(() => _working = true);
    final ok = await _pro.buy(p);
    if (!ok) {
      ref.read(adServiceProvider).clearAppOpenSuppression();
      if (mounted) {
        setState(() => _working = false);
        _snack(
            'Google Play could not open. Check your connection and try again.');
      }
    }
  }

  Future<void> _restore() async {
    setState(() => _working = true);
    await _pro.restore();
    if (!mounted) return;
    setState(() => _working = false);
    final isPro = ref.read(isProProvider);
    _snack(isPro
        ? 'SnapSpec Pro is active on this phone.'
        : 'No SnapSpec Pro purchase was found for the Google account on '
            'this phone, or Google Play could not be reached.');
    if (isPro && widget.reason != null && !_popped && mounted) {
      _popped = true;
      Navigator.of(context).pop(ProOutcome.becamePro);
    }
  }

  // ------------------------------------------------------------ wording

  static String _name(ProPlan p) => p.isYearly
      ? 'Yearly'
      : p.isMonthly
          ? 'Monthly'
          : 'Pro';

  /// Main button label for [p].
  static String ctaLabel(ProPlan p) {
    final trial = ProPricing.trialShort(p.freeTrialPeriod);
    if (trial != null) return 'Start $trial free trial';
    return 'Get ${_name(p)} for ${ProPricing.shortPrice(p.price)}';
  }

  /// The required wording next to the button: price, renewal, trial end and
  /// how to cancel.
  static String disclosure(ProPlan p, DateTime now) {
    final price = ProPricing.shortPrice(p.price);
    final per = ProPricing.periodWord(p.period);
    final every = ProPricing.everyPeriod(p.period);
    final trialDays = ProPricing.days(p.freeTrialPeriod);
    final end = ProPricing.trialEnd(p.freeTrialPeriod, now);
    if (trialDays != null && end != null) {
      return 'Free for $trialDays days, then $price/$per from $end. Renews '
          '$every until you cancel. Cancel anytime in Google Play before '
          '$end and you won\'t be charged.';
    }
    return '$price a $per, charged today. Renews $every until you cancel. '
        'Cancel anytime in Google Play.';
  }

  // ------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isPro = ref.watch(isProProvider);
    final now = ref.watch(clockProvider)();
    final chosen = _chosen;
    final reason = widget.reason;

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: const SnapAppBar(title: 'SnapSpec Pro'),
      bottomNavigationBar: (isPro || (chosen == null && reason == null))
          ? null
          : _BottomBar(
              cta: chosen == null ? null : ctaLabel(chosen),
              disclosure: chosen == null ? null : disclosure(chosen, now),
              working: _working,
              onBuy: chosen == null ? null : () => _buy(chosen),
              adLabel: switch (reason) {
                ProReason.freeUsesUsed => 'Continue with a short ad',
                ProReason.premiumTool => 'Watch a short ad instead',
                null => null,
              },
              onAd: () {
                if (_popped) return;
                _popped = true;
                Navigator.of(context).pop(ProOutcome.continueWithAd);
              },
            ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sidePad = math.max(
            Space.xl,
            (constraints.maxWidth - AppBreakpoints.maxContentWidth) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(sidePad, Space.sm, sidePad, Space.xxl),
            children: [
              if (reason != null && !isPro) ...[
                _ReasonBanner(
                    reason: reason,
                    month: DateFormat('MMMM', 'en_US').format(now)),
                const SizedBox(height: Space.lg),
              ],
              const _Hero(),
              const SizedBox(height: Space.xl),
              if (isPro) ...[
                _ProActive(plan: ref.watch(entitlementProvider).plan),
                const SizedBox(height: Space.xl),
              ],
              if (!isPro && chosen?.freeTrialPeriod != null) ...[
                _TrialTimeline(plan: chosen!, now: now),
                const SizedBox(height: Space.xl),
              ],
              const _Benefits(),
              if (!isPro) ...[
                const SizedBox(height: Space.sm),
                Text('Choose your plan',
                    style: AppText.section.copyWith(color: c.ink)),
                const SizedBox(height: Space.md),
                if (_plans == null)
                  const Padding(
                    padding: EdgeInsets.all(Space.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_shown.isEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SnapSpec Pro can\'t be bought right now. Make sure you are '
                        'online and the Google Play Store is installed and signed in, '
                        'then try again.',
                        style: AppText.body.copyWith(color: c.mutedInk),
                      ),
                      const SizedBox(height: Space.sm),
                      OutlinedButton.icon(
                        onPressed: _working ? null : _load,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Try again'),
                      ),
                    ],
                  )
                else
                  for (final p in _shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: _PlanOption(
                        plan: p,
                        recommended: p == _hero,
                        savings: p.isYearly && _monthly != null
                            ? ProPricing.savingsPercent(_monthly!, p)
                            : null,
                        selected: p.basePlanId == chosen?.basePlanId,
                        onTap: _working
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() => _selected = p.basePlanId);
                              },
                      ),
                    ),
              ],
              const SizedBox(height: Space.md),
              const _Comparison(),
              const SizedBox(height: Space.md),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: Space.sm,
                children: [
                  TextButton(
                    onPressed: _working ? null : _restore,
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    child: const Text('Restore purchases'),
                  ),
                  TextButton(
                    onPressed: () => Legal.open(context, Legal.termsUrl),
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    child: const Text('Terms'),
                  ),
                  TextButton(
                    onPressed: () => Legal.open(context, Legal.privacyUrl),
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    child: const Text('Privacy policy'),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(
                'Subscriptions are billed to your Google account through Google '
                'Play and renew automatically at the end of each period until you '
                'cancel. You can cancel anytime in Google Play (Payments & '
                'subscriptions) and keep Pro until the end of the period you paid '
                'for. SnapSpec never sees your payment details.',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.mutedInk),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- pieces

class _ReasonBanner extends StatelessWidget {
  final ProReason reason;
  final String month;
  const _ReasonBanner({required this.reason, required this.month});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final limit = AllowanceNotifier.monthlyFreeUses;
    final (icon, title, body) = switch (reason) {
      ProReason.freeUsesUsed => (
          Icons.hourglass_bottom_rounded,
          'You\'ve used your $limit free uses for $month',
          'Go Pro for unlimited use with no ads, or continue with a short ad. '
              'Free uses come back on the 1st.',
        ),
      ProReason.premiumTool => (
          Icons.workspace_premium_outlined,
          'This is a premium tool',
          'Pro includes it, with no ad first. Or watch one short ad to use it '
              'for this file.',
        ),
    };
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.warningWash,
        borderRadius: Radii.lgAll,
        border: c.highContrast ? c.cardBorder(c.warning) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c.warning),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.bodyStrong.copyWith(color: c.ink)),
                const SizedBox(height: Space.xs),
                Text(body, style: AppText.body.copyWith(color: c.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        gradient: c.headerGradient,
        borderRadius: Radii.xlAll,
        boxShadow: (c.isDark || c.highContrast)
            ? null
            : [
                BoxShadow(
                  color: c.primary.withValues(alpha: 0.25),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: c.onHeader.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              border: Border.all(color: c.onHeader.withValues(alpha: 0.28)),
            ),
            child: Icon(Icons.workspace_premium_rounded,
                size: 32, color: c.onHeader),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.onHeader.withValues(alpha: 0.18),
                    borderRadius: Radii.pillAll,
                  ),
                  child: Text(
                    'SNAPSPEC PRO',
                    style: AppText.caption.copyWith(
                      color: c.onHeader,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: Space.xs),
                Text('Every tool. Zero ads.',
                    style: AppText.title.copyWith(
                        color: c.onHeader, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text('Unlimited offline work — cancel anytime.',
                    style: AppText.caption
                        .copyWith(color: c.onHeader.withValues(alpha: 0.9))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrialTimeline extends StatelessWidget {
  final ProPlan plan;
  final DateTime now;
  const _TrialTimeline({required this.plan, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final days = ProPricing.days(plan.freeTrialPeriod) ?? 7;
    final end = ProPricing.trialEnd(plan.freeTrialPeriod, now) ?? 'trial end';
    final price = ProPricing.shortPrice(plan.price);
    final per = ProPricing.periodWord(plan.period);
    final reminderDay = (days - 2).clamp(1, days);

    Widget step({
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required bool last,
    }) =>
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color:
                          color.withValues(alpha: c.highContrast ? 1.0 : 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon,
                        size: 16, color: c.highContrast ? c.onPrimary : color),
                  ),
                  if (!last)
                    Expanded(
                      child: Container(
                        width: 2,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        color: c.border,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: last ? 0 : Space.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: AppText.bodyStrong.copyWith(color: c.ink)),
                      Text(subtitle,
                          style: AppText.caption.copyWith(color: c.mutedInk)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How your free trial works',
              style: AppText.bodyStrong
                  .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
          const SizedBox(height: Space.md),
          step(
            icon: Icons.lock_open_rounded,
            color: c.verified,
            title: 'Today — Free',
            subtitle: 'Unlock every tool with zero ads immediately.',
            last: false,
          ),
          step(
            icon: Icons.notifications_active_outlined,
            color: c.primary,
            title: 'Day $reminderDay — Easy to cancel',
            subtitle: 'Cancel anytime in Google Play before $end.',
            last: false,
          ),
          step(
            icon: Icons.event_available_rounded,
            color: c.warning,
            title: 'Day $days ($end) — $price/$per',
            subtitle: 'Only charged if you decide to keep SnapSpec Pro.',
            last: true,
          ),
        ],
      ),
    );
  }
}

class _ProActive extends StatelessWidget {
  final String? plan;
  const _ProActive({required this.plan});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final which = switch (plan) {
      'yearly' => 'Yearly plan',
      'monthly' => 'Monthly plan',
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.verifiedWash,
        borderRadius: Radii.lgAll,
        border: c.highContrast ? c.cardBorder(c.verified) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.verified_rounded, color: c.verified),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text('You have SnapSpec Pro. Thank you!',
                    style: AppText.bodyStrong.copyWith(color: c.ink)),
              ),
            ],
          ),
          if (which != null) ...[
            const SizedBox(height: Space.xs),
            Text(which, style: AppText.body.copyWith(color: c.ink)),
          ],
          const SizedBox(height: Space.md),
          OutlinedButton(
            onPressed: () => Legal.open(context, manageSubscriptionUrl),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
            child: const Text('Manage or cancel in Google Play'),
          ),
        ],
      ),
    );
  }
}

class _Benefits extends StatelessWidget {
  const _Benefits();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    Widget row(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(Space.sm),
                decoration: BoxDecoration(
                  color: c.primaryWash,
                  borderRadius: Radii.smAll,
                ),
                child: Icon(icon, color: c.primary, size: 22),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: AppText.bodyStrong.copyWith(color: c.ink)),
                    const SizedBox(height: 2),
                    Text(body, style: AppText.body.copyWith(color: c.mutedInk)),
                  ],
                ),
              ),
            ],
          ),
        );
    return Column(
      children: [
        row(Icons.block_rounded, 'No ads',
            'No banners, no ads while your files are made.'),
        row(
            Icons.workspace_premium_outlined,
            'Every premium tool',
            'Remove background, passport photos, Redact and 5 more, with '
                'no ad first.'),
        row(Icons.all_inclusive_rounded, 'No monthly limit',
            'Use every tool as often as you like.'),
        row(Icons.wifi_off_rounded, 'Works offline',
            'Works without the internet for up to 14 days between checks.'),
      ],
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final limit = AllowanceNotifier.monthlyFreeUses;
    TableRow row(String label, String free, String pro, {bool head = false}) {
      final style = head
          ? AppText.caption
              .copyWith(color: c.mutedInk, fontWeight: FontWeight.w700)
          : AppText.body.copyWith(color: c.ink);
      Widget cell(String t, TextStyle s, {TextAlign align = TextAlign.start}) =>
          Padding(
            padding: const EdgeInsets.symmetric(
                vertical: Space.sm, horizontal: Space.xs),
            child: Text(t, textAlign: align, style: s),
          );
      return TableRow(children: [
        cell(label, style),
        cell(free, style, align: TextAlign.center),
        cell(
            pro,
            head
                ? style.copyWith(color: c.primary)
                : style.copyWith(color: c.primary, fontWeight: FontWeight.w700),
            align: TextAlign.center),
      ]);
    }

    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: Border.all(color: c.border, width: c.borderWidth),
      ),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.4),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          row('', 'Free', 'Pro', head: true),
          row('Uses without ads', '$limit a month', 'Unlimited'),
          row('Premium tools', 'One ad each', 'Included'),
          row('Works offline', 'Partly', 'Yes'),
        ],
      ),
    );
  }
}

class _PlanOption extends StatelessWidget {
  final ProPlan plan;
  final bool recommended;
  final int? savings;
  final bool selected;
  final VoidCallback? onTap;

  const _PlanOption({
    required this.plan,
    required this.recommended,
    required this.savings,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final name = plan.isYearly
        ? 'Yearly'
        : plan.isMonthly
            ? 'Monthly'
            : 'Pro';
    final price =
        '${ProPricing.shortPrice(plan.price)} / ${ProPricing.periodWord(plan.period)}';
    final perMonth = plan.isYearly ? ProPricing.perMonth(plan) : null;
    final trial = ProPricing.trialLabel(plan.freeTrialPeriod);
    final badge = recommended
        ? (savings != null ? 'Best value — save $savings%' : 'Best value')
        : null;

    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.fast,
        curve: AppMotion.easeOut,
        decoration: BoxDecoration(
          color: selected ? c.primaryWash : c.surface,
          borderRadius: Radii.lgAll,
          border: Border.all(
            color: selected ? c.primary : c.border,
            width: selected ? 2 : c.borderWidth,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: Radii.lgAll,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : AppMotion.fast,
                      child: Icon(
                        selected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        key: ValueKey(selected),
                        color: selected ? c.primary : c.mutedInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: Space.sm,
                          runSpacing: Space.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(name,
                                style:
                                    AppText.bodyStrong.copyWith(color: c.ink)),
                            if (badge != null)
                              _Chip(
                                  text: badge,
                                  background: c.verified,
                                  foreground: c.onPrimary),
                          ],
                        ),
                        const SizedBox(height: Space.xs),
                        Text(price,
                            style: AppText.title.copyWith(color: c.ink)),
                        if (perMonth != null) ...[
                          const SizedBox(height: 2),
                          Text('only $perMonth/month',
                              style: AppText.bodyStrong
                                  .copyWith(color: c.verified)),
                        ],
                        if (plan.isMonthly) ...[
                          const SizedBox(height: 2),
                          Text('Billed every month',
                              style: AppText.body.copyWith(color: c.mutedInk)),
                        ],
                        if (trial != null) ...[
                          const SizedBox(height: Space.sm),
                          _Chip(
                              text: trial,
                              background: c.primary,
                              foreground: c.onPrimary),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  final Color background, foreground;
  const _Chip(
      {required this.text, required this.background, required this.foreground});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: Radii.pillAll,
        ),
        child: Text(text,
            style: AppText.caption
                .copyWith(color: foreground, fontWeight: FontWeight.w700)),
      );
}

class _BottomBar extends StatelessWidget {
  final String? cta;
  final String? disclosure;
  final bool working;
  final VoidCallback? onBuy;
  final String? adLabel;
  final VoidCallback onAd;

  const _BottomBar({
    required this.cta,
    required this.disclosure,
    required this.working,
    required this.onBuy,
    required this.adLabel,
    required this.onAd,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AdaptiveBottomBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cta != null) ...[
            SubtleButtonSheen(
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: working ? null : onBuy,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    minimumSize: const Size.fromHeight(54),
                    shape:
                        const RoundedRectangleBorder(borderRadius: Radii.mdAll),
                  ),
                  child: working
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: c.onPrimary),
                        )
                      : Text(cta!,
                          style: AppText.bodyStrong
                              .copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(disclosure ?? '',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.mutedInk)),
          ],
          if (adLabel != null)
            TextButton(
              onPressed: working ? null : onAd,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(adLabel!),
            ),
        ],
      ),
    );
  }
}
