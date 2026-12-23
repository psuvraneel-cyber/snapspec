import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads/ad_service.dart';

/// Public legal pages (GitHub Pages) and the government non-affiliation
/// disclaimer required by Google Play's policy on government information.
class Legal {
  static const String siteBase = 'https://psuvraneel-cyber.github.io/snapspec';
  static const String privacyUrl = '$siteBase/privacy.html';
  static const String termsUrl = '$siteBase/terms.html';
  static const String disclaimerUrl = '$siteBase/disclaimer.html';
  static const String contactEmail = 'psuvraneel@gmail.com';

  static const String shortDisclaimer =
      'SnapSpec is an independent app. It is not affiliated with, endorsed by '
      'or connected to any government, exam body, bank or portal. Always check '
      'the official notification before you submit.';

  static const String fullDisclaimer =
      'SnapSpec is an independent tool made by Suvraneel Paul. It is not '
      'affiliated with, endorsed by, or acting on behalf of any government '
      'department or agency, examination body, university, bank or portal — '
      'including SSC, UPSC, IBPS, SBI, RBI, NTA, state commissions, Protean '
      '(NSDL), UTIITSL, the Income Tax Department or Passport Seva.\n\n'
      'SnapSpec does not submit applications or connect to any official '
      'portal. It only resizes and compresses files on your phone.\n\n'
      'Size and format requirements shown in the app are collected from '
      'publicly available official notifications and can change at any time. '
      'Always confirm them on the official website before you apply. Official '
      'sources are listed at $disclaimerUrl.';

  /// Main official websites for the portals in the catalogue.
  static const officialSources = <(String, String)>[
    ('Staff Selection Commission (SSC)', 'https://ssc.gov.in'),
    ('Union Public Service Commission (UPSC)', 'https://upsc.gov.in'),
    ('Institute of Banking Personnel Selection (IBPS)', 'https://www.ibps.in'),
    ('National Testing Agency (NTA)', 'https://nta.ac.in'),
    ('Passport Seva', 'https://www.passportindia.gov.in'),
    ('PAN (Protean / NSDL)', 'https://onlineservices.proteantech.in'),
    ('PAN (UTIITSL)', 'https://www.pan.utiitsl.com'),
    ('Income Tax Department', 'https://www.incometax.gov.in'),
  ];

  static Future<void> open(BuildContext context, String url) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(adServiceProvider)
          .suppressNextAppOpen();
    } catch (_) {
      // Bare widget tests may omit ProviderScope.
    }
    final ok =
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)
            .catchError((_) => false);
    if (!ok) {
      messenger.showSnackBar(SnackBar(
        content: Text('Could not open $url'),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }
}
