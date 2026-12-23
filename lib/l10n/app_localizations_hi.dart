// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get appTitle => 'SnapSpec: फ़ोटो और PDF टूल्स';

  @override
  String get searchHint => 'टूल्स, फ़ॉर्म या परीक्षा खोजें';

  @override
  String get addNameDopSlate =>
      'अभ्यर्थी का नाम और फ़ोटो की तारीख़ पट्टी जोड़ें';

  @override
  String get cleanWhitePaper => 'साफ़ सफ़ेद कागज़ (हस्ताक्षर छाया हटाएँ)';

  @override
  String get shrinkAndVerify => 'पोर्टल नियम के अनुसार फिट करें';

  @override
  String get compliancePassed =>
      'आकार, पिक्सेल और फ़ॉर्मेट पोर्टल नियमों से मेल खाते हैं';

  @override
  String get verifiedVaultHistory => 'आपका वॉल्ट';

  @override
  String get saveToVault => 'केवल वॉल्ट में रखें';

  @override
  String get savedSuccess => 'वॉल्ट में सुरक्षित सहेजा गया!';

  @override
  String get homeHeadline => 'निजी PDF और फ़ोटो टूल्स';

  @override
  String get searchExamOrId => 'टूल्स, फ़ॉर्म या परीक्षा खोजें';

  @override
  String get privacyLine =>
      'आपकी फ़ाइलें आपके फ़ोन पर ही प्रोसेस होती हैं, कभी अपलोड नहीं होतीं।';

  @override
  String get continueWhereLeft => 'जहाँ छोड़ा था वहाँ से जारी रखें';

  @override
  String nextDocument(String name) {
    return 'अगला: $name';
  }

  @override
  String get resume => 'जारी रखें';

  @override
  String get popularThisSeason => 'सटीक आकार नियमों वाले फ़ॉर्म';

  @override
  String get viewAll => 'सभी देखें';

  @override
  String get quickTools => 'लोकप्रिय टूल्स';

  @override
  String get browseByCategory => 'श्रेणी के अनुसार फ़ॉर्म देखें';

  @override
  String get navHome => 'होम';

  @override
  String get navTools => 'टूल्स';

  @override
  String get navVault => 'वॉल्ट';

  @override
  String get navSettings => 'सेटिंग्स';

  @override
  String documentsCount(int count) {
    return '$count दस्तावेज़';
  }

  @override
  String get findYourPortal => 'खोजें';
}
