class PortalPreset {
  final String presetId;
  final String category;
  final String portalName;
  final String slotName;
  final String docFormat; // 'JPG' | 'PNG' | 'PDF'
  final int targetWidthPx;
  final int targetHeightPx;
  final int targetDpi;
  final int minSizeKb;
  final int maxSizeKb;
  final bool requiresNameDopSlate;
  final bool requiresWhiteBgClean;
  final int versionNumber;

  /// Official notice the spec was taken from, and when it was last checked.
  /// Null until someone verifies the preset against the source.
  final String? sourceUrl;
  final DateTime? lastVerified;

  /// Quick tool "Resize photo to KB": [targetWidthPx] x [targetHeightPx] is
  /// only a maximum. The photo keeps its whole picture and shape, and its
  /// pixel size is lowered only as far as the KB limit needs. Never set from
  /// the catalogue JSON.
  final bool flexibleSize;

  bool get isVerified => sourceUrl != null && lastVerified != null;

  const PortalPreset({
    required this.presetId,
    required this.category,
    required this.portalName,
    required this.slotName,
    required this.docFormat,
    required this.targetWidthPx,
    required this.targetHeightPx,
    required this.targetDpi,
    required this.minSizeKb,
    required this.maxSizeKb,
    this.requiresNameDopSlate = false,
    this.requiresWhiteBgClean = false,
    this.versionNumber = 1,
    this.sourceUrl,
    this.lastVerified,
    this.flexibleSize = false,
  });

  factory PortalPreset.fromJson(Map<String, dynamic> json) {
    return PortalPreset(
      presetId: json['preset_id'] as String,
      category: json['category'] as String,
      portalName: json['portal_name'] as String,
      slotName: json['slot_name'] as String,
      docFormat: json['doc_format'] as String,
      targetWidthPx: (json['target_width_px'] as num?)?.toInt() ?? 413,
      targetHeightPx: (json['target_height_px'] as num?)?.toInt() ?? 531,
      targetDpi: (json['target_dpi'] as num?)?.toInt() ?? 200,
      minSizeKb: (json['min_size_kb'] as num).toInt(),
      maxSizeKb: (json['max_size_kb'] as num).toInt(),
      requiresNameDopSlate: json['requires_name_dop_slate'] as bool? ?? false,
      requiresWhiteBgClean: json['requires_white_bg_clean'] as bool? ?? false,
      versionNumber: (json['version_number'] as num?)?.toInt() ?? 1,
      sourceUrl: json['source_url'] as String?,
      lastVerified: json['last_verified'] == null
          ? null
          : DateTime.tryParse(json['last_verified'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        'preset_id': presetId,
        'category': category,
        'portal_name': portalName,
        'slot_name': slotName,
        'doc_format': docFormat,
        'target_width_px': targetWidthPx,
        'target_height_px': targetHeightPx,
        'target_dpi': targetDpi,
        'min_size_kb': minSizeKb,
        'max_size_kb': maxSizeKb,
        'requires_name_dop_slate': requiresNameDopSlate,
        'requires_white_bg_clean': requiresWhiteBgClean,
        'version_number': versionNumber,
        if (sourceUrl != null) 'source_url': sourceUrl,
        if (lastVerified != null)
          'last_verified': lastVerified!.toIso8601String().substring(0, 10),
      };
}
