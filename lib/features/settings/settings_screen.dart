import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ads/ad_service.dart';
import '../../core/ads/native_ad_card.dart';
import '../../core/app_info.dart';
import '../../core/legal.dart';
import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/update/app_update_service.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/page_header.dart';
import '../../l10n/app_localizations.dart';
import '../../core/monetization/allowance.dart';
import '../../core/monetization/entitlement.dart';
import '../portal/spec_card_share.dart';
import '../privacy/privacy_promise_screen.dart';
import '../pro/pro_widgets.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  AdService? _ads;
  Future<bool>? _privacyOptionsFuture;

  void _refreshPrivacyOptions() {
    final ads = _ads;
    if (ads == null) return;
    setState(() {
      _privacyOptionsFuture = ads.privacyOptionsRequired();
    });
  }

  void _onAdsReadyChanged() {
    if (!mounted) return;
    _refreshPrivacyOptions();
  }

  @override
  void dispose() {
    _ads?.ready.removeListener(_onAdsReadyChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final highContrast = ref.watch(highContrastProvider);
    final themeMode = ref.watch(themeModeProvider);
    final userGoal = ref.watch(userGoalProvider);
    final ads = ref.watch(adServiceProvider);
    final isPro = ref.watch(isProProvider);

    if (!identical(_ads, ads)) {
      _ads?.ready.removeListener(_onAdsReadyChanged);
      _ads = ads;
      _ads!.ready.addListener(_onAdsReadyChanged);
      _privacyOptionsFuture = ads.privacyOptionsRequired();
    }

    Widget card(List<Widget> children) => Container(
          margin: const EdgeInsets.only(bottom: Space.lg),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: Radii.lgAll,
            border: c.cardBorder(),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        );

    Widget label(String text) => Padding(
          padding:
              const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.sm),
          child: Text(
            text,
            style: AppText.section.copyWith(color: c.ink),
          ),
        );

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: SnapAppBar(
        title: l10n?.navSettings ?? 'Settings',
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sidePad = math.max(
            Space.lg,
            (constraints.maxWidth - AppBreakpoints.maxContentWidth) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(sidePad, Space.lg, sidePad, Space.xxl),
            children: [
              label('SnapSpec Pro'),
              card([const ProSettingsCard()]),
              label('Privacy'),
              card([
                ListTile(
                  leading:
                      Icon(Icons.verified_user_outlined, color: c.verified),
                  title: const Text('Privacy promise'),
                  subtitle: const Text(
                      'How SnapSpec handles your files, in plain English'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const PrivacyPromiseScreen())),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.lock_outline, color: c.verified),
                  title: Text(l10n?.privacyLine ??
                      'Your files are processed on your phone, never uploaded.'),
                  subtitle: const Text(
                      'Photos, signatures and PDFs stay on this device.'),
                ),
                if (!isPro) ...[
                  Divider(height: 1, color: c.border),
                  ListTile(
                    leading: Icon(Icons.campaign_outlined, color: c.primary),
                    title: const Text('Ads keep SnapSpec free'),
                    subtitle: const Text(
                        'Free tools have ${AllowanceNotifier.monthlyFreeUses} uses a '
                        'month without ads. After that, and for premium tools, ads '
                        'from Google AdMob are shown, which need the internet. '
                        'Google may use your device\'s advertising ID to show and '
                        'measure ads. SnapSpec Pro removes all ads.'),
                  ),
                ],
                if (!isPro)
                  FutureBuilder<bool>(
                    future: _privacyOptionsFuture,
                    builder: (context, snap) {
                      if (snap.data != true) return const SizedBox.shrink();
                      return Column(
                        children: [
                          Divider(height: 1, color: c.border),
                          ListTile(
                            leading: Icon(Icons.tune, color: c.primary),
                            title: const Text('Privacy choices'),
                            subtitle: const Text('Change your ad consent'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () async {
                              await ads.showPrivacyOptions();
                              if (mounted) _refreshPrivacyOptions();
                            },
                          ),
                        ],
                      );
                    },
                  ),
              ]),
              label('Display'),
              card([
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      Space.lg, Space.md, Space.lg, Space.xs),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      highContrast
                          ? 'Appearance (overridden by High contrast)'
                          : 'Appearance',
                      style: AppText.caption.copyWith(color: c.mutedInk),
                    ),
                  ),
                ),
                RadioGroup<ThemeMode>(
                  groupValue: themeMode,
                  onChanged: (v) {
                    if (v != null) {
                      ref.read(themeModeProvider.notifier).state = v;
                    }
                  },
                  child: const Column(
                    children: [
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.system,
                        title: Text('System default'),
                        visualDensity: VisualDensity.compact,
                      ),
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.light,
                        title: Text('Light'),
                        visualDensity: VisualDensity.compact,
                      ),
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.dark,
                        title: Text('Dark'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.border),
                SwitchListTile(
                  title: const Text('High contrast'),
                  subtitle: const Text(
                      'Black text, thick borders and no gradients. Overrides Appearance.'),
                  value: highContrast,
                  onChanged: (v) =>
                      ref.read(highContrastProvider.notifier).state = v,
                ),
              ]),
              label('Focus & language'),
              card([
                Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Primary focus',
                        style: AppText.caption.copyWith(color: c.mutedInk),
                      ),
                      const SizedBox(height: Space.xs),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          ChoiceChip(
                            label: const Text('Exam forms'),
                            selected: userGoal == UserGoal.exams,
                            onSelected: (_) => ref
                                .read(userGoalProvider.notifier)
                                .state = UserGoal.exams,
                          ),
                          ChoiceChip(
                            label: const Text('Govt ID'),
                            selected: userGoal == UserGoal.govtId,
                            onSelected: (_) => ref
                                .read(userGoalProvider.notifier)
                                .state = UserGoal.govtId,
                          ),
                          ChoiceChip(
                            label: const Text('PDF & tools'),
                            selected: userGoal == UserGoal.tools,
                            onSelected: (_) => ref
                                .read(userGoalProvider.notifier)
                                .state = UserGoal.tools,
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.md),
                      Text(
                        'Language: English (full Hindi translation coming soon).',
                        style: AppText.caption.copyWith(color: c.mutedInk),
                      ),
                    ],
                  ),
                ),
              ]),
              label('Storage'),
              card([
                ListenableBuilder(
                  listenable: ref.watch(documentRepositoryProvider),
                  builder: (context, _) {
                    final repo = ref.read(documentRepositoryProvider);
                    final versions = repo.allVersions;
                    final totalKb = versions.fold<double>(
                        0, (sum, v) => sum + v.outputSizeKb);
                    final sizeText = totalKb >= 1024
                        ? '${(totalKb / 1024).toStringAsFixed(1)} MB'
                        : '${totalKb.toStringAsFixed(0)} KB';
                    return ListTile(
                      leading:
                          Icon(Icons.folder_special_outlined, color: c.primary),
                      title: const Text('Saved Vault files'),
                      subtitle: Text(
                        versions.isEmpty
                            ? '0 files saved on this device'
                            : '${versions.length} ${versions.length == 1 ? 'file' : 'files'} • $sizeText on device',
                      ),
                    );
                  },
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading:
                      Icon(Icons.cleaning_services_outlined, color: c.primary),
                  title: const Text('Clear temporary cache'),
                  subtitle: const Text(
                      'Removes temporary share copies from your phone'),
                  onTap: () async {
                    await TempFiles.purgeShareDir();
                    await TempFiles.purgeInboundShareDir();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Temporary cache cleared'),
                      behavior: SnackBarBehavior.floating,
                    ));
                  },
                ),
              ]),
              label('About & legal'),
              card([
                ListTile(
                  leading:
                      Icon(Icons.account_balance_outlined, color: c.warning),
                  title: const Text('Not affiliated with any government'),
                  subtitle: const Text(Legal.shortDisclaimer),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Disclaimer'),
                      content: const SingleChildScrollView(
                        child: Text(Legal.fullDisclaimer),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Legal.open(ctx, Legal.disclaimerUrl),
                          child: const Text('Official sources'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.privacy_tip_outlined, color: c.primary),
                  title: const Text('Privacy policy'),
                  trailing: const Icon(Icons.open_in_new, size: 20),
                  onTap: () => Legal.open(context, Legal.privacyUrl),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.gavel_outlined, color: c.primary),
                  title: const Text('Terms and conditions'),
                  trailing: const Icon(Icons.open_in_new, size: 20),
                  onTap: () => Legal.open(context, Legal.termsUrl),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.mail_outline, color: c.primary),
                  title: const Text('Contact'),
                  subtitle: const Text(Legal.contactEmail),
                  onTap: () =>
                      Legal.open(context, 'mailto:${Legal.contactEmail}'),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.description_outlined, color: c.primary),
                  title: const Text('Open-source licences'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'SnapSpec: Photo & PDF Tools',
                  ),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.system_update_outlined, color: c.primary),
                  title: const Text('Check for updates'),
                  subtitle:
                      const Text('Look for newer releases on Google Play'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => AppUpdateCoordinator.checkAndPrompt(
                    context,
                    ref,
                    userInitiated: true,
                  ),
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.share_outlined, color: c.primary),
                  title: const Text('Share SnapSpec with friends'),
                  subtitle: const Text(
                      'Help classmates resize exam photos & PDFs offline'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    ref.read(adServiceProvider).suppressNextAppOpen();
                    Share.share(
                      'SnapSpec resizes exam photos, signatures & PDFs right on your phone with zero uploads: ${SpecCardShare.playStoreUrl}',
                    );
                  },
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  leading: Icon(Icons.info_outline, color: c.primary),
                  title: const Text('Version'),
                  subtitle: const Text(kAppVersionLabel),
                  onTap: () => AppUpdateCoordinator.checkAndPrompt(
                    context,
                    ref,
                    userInitiated: true,
                  ),
                ),
              ]),
              const NativeAdCard(size: NativeCardSize.small),
            ],
          );
        },
      ),
    );
  }
}
