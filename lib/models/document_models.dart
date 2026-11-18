class DocumentRecord {
  final String documentId;
  final String? userId;
  final String title;
  final String sourceMimeType;
  final String originalLocalUri;
  final int originalSizeBytes;
  final int? originalWidthPx;
  final int? originalHeightPx;
  final int? originalDpi;
  final String sha256Checksum;
  final DateTime createdAt;

  const DocumentRecord({
    required this.documentId,
    this.userId,
    required this.title,
    required this.sourceMimeType,
    required this.originalLocalUri,
    required this.originalSizeBytes,
    this.originalWidthPx,
    this.originalHeightPx,
    this.originalDpi,
    required this.sha256Checksum,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'document_id': documentId,
        'user_id': userId,
        'title': title,
        'source_mime_type': sourceMimeType,
        'original_local_uri': originalLocalUri,
        'original_size_bytes': originalSizeBytes,
        'original_width_px': originalWidthPx,
        'original_height_px': originalHeightPx,
        'original_dpi': originalDpi,
        'sha256_checksum': sha256Checksum,
        'created_at': createdAt.toIso8601String(),
      };

  factory DocumentRecord.fromJson(Map<String, dynamic> j) => DocumentRecord(
        documentId: j['document_id'] as String,
        userId: j['user_id'] as String?,
        title: j['title'] as String,
        sourceMimeType: j['source_mime_type'] as String,
        originalLocalUri: j['original_local_uri'] as String,
        originalSizeBytes: (j['original_size_bytes'] as num).toInt(),
        originalWidthPx: (j['original_width_px'] as num?)?.toInt(),
        originalHeightPx: (j['original_height_px'] as num?)?.toInt(),
        originalDpi: (j['original_dpi'] as num?)?.toInt(),
        sha256Checksum: j['sha256_checksum'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
      );
}

class DocumentVersion {
  final String versionId;
  final String documentId;
  final String presetId;
  final int versionNumber;
  final String outputLocalUri;
  final String outputMimeType;
  final int outputSizeBytes;
  final int targetMinKb;
  final int targetMaxKb;
  final int outputWidthPx;
  final int outputHeightPx;
  final int outputDpi;
  final int jpegQualityApplied;
  final int paddingBytesAdded;
  final String? slateTextApplied;
  final bool whiteBgFilterApplied;
  final String complianceStatus; // 'PASSED' | 'FALLBACK_WARNING' | 'FAILED'
  final int processingDurationMs;
  final DateTime createdAt;

  /// True once a rewarded ad was watched (or none was available) for this
  /// file, so it can be saved or shared again without another ad.
  final bool exportUnlocked;

  const DocumentVersion({
    required this.versionId,
    required this.documentId,
    required this.presetId,
    required this.versionNumber,
    required this.outputLocalUri,
    required this.outputMimeType,
    required this.outputSizeBytes,
    required this.targetMinKb,
    required this.targetMaxKb,
    required this.outputWidthPx,
    required this.outputHeightPx,
    required this.outputDpi,
    required this.jpegQualityApplied,
    required this.paddingBytesAdded,
    this.slateTextApplied,
    required this.whiteBgFilterApplied,
    required this.complianceStatus,
    required this.processingDurationMs,
    required this.createdAt,
    this.exportUnlocked = false,
  });

  double get outputSizeKb => outputSizeBytes / 1024.0;

  DocumentVersion copyWith({String? outputLocalUri, bool? exportUnlocked}) =>
      DocumentVersion(
        versionId: versionId,
        documentId: documentId,
        presetId: presetId,
        versionNumber: versionNumber,
        outputLocalUri: outputLocalUri ?? this.outputLocalUri,
        outputMimeType: outputMimeType,
        outputSizeBytes: outputSizeBytes,
        targetMinKb: targetMinKb,
        targetMaxKb: targetMaxKb,
        outputWidthPx: outputWidthPx,
        outputHeightPx: outputHeightPx,
        outputDpi: outputDpi,
        jpegQualityApplied: jpegQualityApplied,
        paddingBytesAdded: paddingBytesAdded,
        slateTextApplied: slateTextApplied,
        whiteBgFilterApplied: whiteBgFilterApplied,
        complianceStatus: complianceStatus,
        processingDurationMs: processingDurationMs,
        createdAt: createdAt,
        exportUnlocked: exportUnlocked ?? this.exportUnlocked,
      );

  Map<String, dynamic> toJson() => {
        'version_id': versionId,
        'document_id': documentId,
        'preset_id': presetId,
        'version_number': versionNumber,
        'output_local_uri': outputLocalUri,
        'output_mime_type': outputMimeType,
        'output_size_bytes': outputSizeBytes,
        'target_min_kb': targetMinKb,
        'target_max_kb': targetMaxKb,
        'output_width_px': outputWidthPx,
        'output_height_px': outputHeightPx,
        'output_dpi': outputDpi,
        'jpeg_quality_applied': jpegQualityApplied,
        'padding_bytes_added': paddingBytesAdded,
        'slate_text_applied': slateTextApplied,
        'white_bg_filter_applied': whiteBgFilterApplied,
        'compliance_status': complianceStatus,
        'processing_duration_ms': processingDurationMs,
        'created_at': createdAt.toIso8601String(),
        'export_unlocked': exportUnlocked,
      };

  factory DocumentVersion.fromJson(Map<String, dynamic> j) => DocumentVersion(
        versionId: j['version_id'] as String,
        documentId: j['document_id'] as String,
        presetId: j['preset_id'] as String,
        versionNumber: (j['version_number'] as num).toInt(),
        outputLocalUri: j['output_local_uri'] as String,
        outputMimeType: j['output_mime_type'] as String,
        outputSizeBytes: (j['output_size_bytes'] as num).toInt(),
        targetMinKb: (j['target_min_kb'] as num).toInt(),
        targetMaxKb: (j['target_max_kb'] as num).toInt(),
        outputWidthPx: (j['output_width_px'] as num).toInt(),
        outputHeightPx: (j['output_height_px'] as num).toInt(),
        outputDpi: (j['output_dpi'] as num).toInt(),
        jpegQualityApplied: (j['jpeg_quality_applied'] as num).toInt(),
        paddingBytesAdded: (j['padding_bytes_added'] as num).toInt(),
        slateTextApplied: j['slate_text_applied'] as String?,
        whiteBgFilterApplied: j['white_bg_filter_applied'] as bool,
        complianceStatus: j['compliance_status'] as String,
        processingDurationMs: (j['processing_duration_ms'] as num).toInt(),
        createdAt: DateTime.parse(j['created_at'] as String),
        // Files saved before ads existed stay free to re-share.
        exportUnlocked: j['export_unlocked'] as bool? ?? true,
      );
}

class UserPreference {
  final String userId;
  final String localeCode; // 'en' | 'bn' | 'hi'
  final String? defaultCandidateName;
  final int defaultDpi;
  final bool highContrastMode;
  final bool preserveExifMetadata;
  final DateTime? rewardedAdFreeUntil;
  final int completedExportsCount;

  const UserPreference({
    required this.userId,
    this.localeCode = 'en',
    this.defaultCandidateName,
    this.defaultDpi = 200,
    this.highContrastMode = false,
    this.preserveExifMetadata = false,
    this.rewardedAdFreeUntil,
    this.completedExportsCount = 0,
  });
}

class AuditLog {
  final String logId;
  final String sessionId;
  final String? userId;
  final String eventType;
  final String stageName;
  final String? presetId;
  final int? inputSizeBytes;
  final int? outputSizeBytes;
  final int? latencyMs;
  final String? errorCode;
  final String appVersion;
  final DateTime createdAt;

  const AuditLog({
    required this.logId,
    required this.sessionId,
    this.userId,
    required this.eventType,
    required this.stageName,
    this.presetId,
    this.inputSizeBytes,
    this.outputSizeBytes,
    this.latencyMs,
    this.errorCode,
    this.appVersion = '1.0.0+1',
    required this.createdAt,
  });
}
