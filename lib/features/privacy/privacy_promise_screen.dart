import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/legal.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_header.dart';

/// Plain-English summary of how SnapSpec handles files and data. Every
/// statement here must stay true to the code and the privacy policy.
class PrivacyPromiseScreen extends StatelessWidget {
  const PrivacyPromiseScreen({super.key});

  static const points = <(IconData, String, String)>[
    (
      Icons.phone_android,
      'Your files stay on your phone',
      'Photos, scans and PDFs are processed on this phone. SnapSpec has no '
          'servers that receive your files, and no accounts.'
    ),
    (
      Icons.memory,
      'Smart features run on your phone too',
      'Scanning, reading text, face guides and background removal use '
          'Google\'s on-device ML Kit. Your images are processed on the phone; '
          'ML Kit may send Google anonymous usage statistics, never your images.'
    ),
    (
      Icons.photo_library_outlined,
      'Only what you pick',
      'SnapSpec uses the system photo and file pickers, so it only sees the '
          'files you choose – not the rest of your gallery.'
    ),
    (
      Icons.campaign_outlined,
      'Ads, honestly',
      'The free version shows Google ads. Google may use your device\'s '
          'advertising ID and device details to show and measure ads – never '
          'your files. In the EEA and UK you can change your choice in '
          'Settings → Privacy choices. With SnapSpec Pro, Google\'s ad service '
          'is not started at all. Pro is bought through Google Play, using '
          'RevenueCat with a random anonymous ID to verify your subscription '
          'and show prices – SnapSpec never sees your payment details.'
    ),
    (
      Icons.delete_outline,
      'Delete anytime',
      'Files you keep in the Vault live only on this phone. Delete them from '
          'the Vault, or uninstall the app to remove everything.'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: const SnapAppBar(title: 'Privacy promise'),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sidePad = math.max(
            Space.xl,
            (constraints.maxWidth - AppBreakpoints.maxContentWidth) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(sidePad, Space.sm, sidePad, Space.xxl),
            children: [
              Container(
                padding: const EdgeInsets.all(Space.lg),
                decoration: BoxDecoration(
                  color: c.verifiedWash,
                  borderRadius: Radii.xlAll,
                  border: c.highContrast ? c.cardBorder(c.verified) : null,
                ),
                child: Row(
                  children: [
                    Icon(Icons.verified_user_outlined,
                        color: c.verified, size: 36),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Text(
                        'Nothing you open in SnapSpec is uploaded.',
                        style: AppText.title.copyWith(
                            color: c.ink, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.lg),
              for (final (icon, title, body) in points)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.lg),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(Space.sm),
                        decoration: BoxDecoration(
                            color: c.primaryWash, borderRadius: Radii.smAll),
                        child: Icon(icon, color: c.primary),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                style: AppText.bodyStrong.copyWith(
                                    color: c.ink, fontWeight: FontWeight.w700)),
                            const SizedBox(height: Space.xs),
                            Text(body,
                                style:
                                    AppText.body.copyWith(color: c.mutedInk)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () => Legal.open(context, Legal.privacyUrl),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Read the full privacy policy'),
              ),
            ],
          );
        },
      ),
    );
  }
}
