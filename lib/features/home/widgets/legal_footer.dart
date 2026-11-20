import '../../../core/legal.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter/material.dart';

/// Non-affiliation disclaimer + policy links (Google Play government-info
/// policy).
class LegalFooter extends StatelessWidget {
  const LegalFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final linkStyle = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm),
      foregroundColor: c.primary,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Space.xxl),
      child: Column(
        children: [
          Text(
            Legal.shortDisclaimer,
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                style: linkStyle,
                onPressed: () => Legal.open(context, Legal.privacyUrl),
                child: const Text('Privacy policy'),
              ),
              TextButton(
                style: linkStyle,
                onPressed: () => Legal.open(context, Legal.termsUrl),
                child: const Text('Terms'),
              ),
              TextButton(
                style: linkStyle,
                onPressed: () => Legal.open(context, Legal.disclaimerUrl),
                child: const Text('Official sources'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
