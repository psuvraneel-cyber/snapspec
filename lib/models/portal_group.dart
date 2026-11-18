import '../core/theme/app_palette.dart';
import 'portal_preset.dart';

/// All document slots that belong to one portal (e.g. SSC CGL: photo,
/// signature, certificate PDF).
class PortalGroup {
  final String portalName;
  final String category;
  final List<PortalPreset> slots;

  const PortalGroup({
    required this.portalName,
    required this.category,
    required this.slots,
  });

  String get shortName => PortalNaming.shortName(portalName);
  String get monogram => PortalNaming.monogram(portalName);
  TintKey get tintKey => PortalNaming.tintKey(portalName, category);

  /// Groups presets by portal, keeping catalogue order.
  static List<PortalGroup> fromPresets(Iterable<PortalPreset> presets) {
    final byName = <String, List<PortalPreset>>{};
    final category = <String, String>{};
    for (final p in presets) {
      byName.putIfAbsent(p.portalName, () => []).add(p);
      category.putIfAbsent(p.portalName, () => p.category);
    }
    return [
      for (final e in byName.entries)
        PortalGroup(
          portalName: e.key,
          category: category[e.key]!,
          slots: List.unmodifiable(e.value),
        ),
    ];
  }
}

class PortalNaming {
  /// Portals featured on the home screen, in display order.
  static const popular = [
    'SSC CGL (Combined Graduate Level)',
    'UPSC Civil Services (IAS/IPS)',
    'IBPS PO / MT',
    'NTA NEET UG',
    'PAN Card (Protean / NSDL Portal)',
    'Passport Seva India (PSK)',
  ];

  static const _overrides = <String, (String, String, TintKey)>{
    'SSC CGL (Combined Graduate Level)': ('SSC CGL', 'SSC', TintKey.blue),
    'UPSC Civil Services (IAS/IPS)': ('UPSC CSE', 'UPSC', TintKey.indigo),
    'IBPS PO / MT': ('IBPS PO', 'IBPS', TintKey.teal),
    'NTA NEET UG': ('NEET UG', 'NEET', TintKey.rose),
    'PAN Card (Protean / NSDL Portal)': ('PAN Card', 'PAN', TintKey.amber),
    'Passport Seva India (PSK)': ('Passport', 'PSK', TintKey.emerald),
  };

  static const _skipWords = {'NTA', 'CONSORTIUM', 'IIM', 'INDIAN'};

  static String shortName(String portalName) {
    final o = _overrides[portalName];
    if (o != null) return o.$1;
    final paren = portalName.indexOf(' (');
    return paren > 0 ? portalName.substring(0, paren) : portalName;
  }

  static String monogram(String portalName) {
    final o = _overrides[portalName];
    if (o != null) return o.$2;
    final words = portalName
        .split(RegExp(r'[\s/]+'))
        .map((w) => w.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase())
        .where((w) => w.isNotEmpty)
        .toList();
    final word = words.firstWhere(
      (w) => !_skipWords.contains(w),
      orElse: () => words.isEmpty ? '?' : words.first,
    );
    return word.length > 4 ? word.substring(0, 4) : word;
  }

  static TintKey tintKey(String portalName, String category) =>
      _overrides[portalName]?.$3 ??
      switch (category) {
        'Exams' => TintKey.blue,
        'Banking' => TintKey.teal,
        'University' => TintKey.rose,
        'Govt_ID' => TintKey.amber,
        _ => TintKey.slate,
      };

  static String categoryLabel(String category) {
    switch (category) {
      case 'Exams':
        return 'Competitive exams';
      case 'Banking':
        return 'Banking';
      case 'University':
        return 'University & state';
      case 'Govt_ID':
        return 'Government ID';
      default:
        return category;
    }
  }
}
