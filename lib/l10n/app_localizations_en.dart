// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'SnapSpec: Photo & PDF Tools';

  @override
  String get searchHint => 'Search tools, forms or exams';

  @override
  String get addNameDopSlate => 'Add Candidate Name & Date of Photo Slate';

  @override
  String get cleanWhitePaper => 'Clean White Paper (Signature Shadow Remover)';

  @override
  String get shrinkAndVerify => 'Fit to portal spec';

  @override
  String get compliancePassed =>
      'Size, pixels and format match the portal rules';

  @override
  String get verifiedVaultHistory => 'Your Vault';

  @override
  String get saveToVault => 'Keep in Vault only';

  @override
  String get savedSuccess => 'Saved to Verified Vault successfully!';

  @override
  String get homeHeadline => 'Private PDF & photo tools';

  @override
  String get searchExamOrId => 'Search tools, forms or exams';

  @override
  String get privacyLine =>
      'Your files are processed on your phone, never uploaded.';

  @override
  String get continueWhereLeft => 'Continue where you left off';

  @override
  String nextDocument(String name) {
    return 'Next: $name';
  }

  @override
  String get resume => 'Resume';

  @override
  String get popularThisSeason => 'Forms with exact size rules';

  @override
  String get viewAll => 'View all';

  @override
  String get quickTools => 'Popular tools';

  @override
  String get browseByCategory => 'Browse forms by category';

  @override
  String get navHome => 'Home';

  @override
  String get navTools => 'Tools';

  @override
  String get navVault => 'Vault';

  @override
  String get navSettings => 'Settings';

  @override
  String documentsCount(int count) {
    return '$count documents';
  }

  @override
  String get findYourPortal => 'Search';
}
