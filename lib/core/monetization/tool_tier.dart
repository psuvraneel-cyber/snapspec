/// Which tools are free and which are premium.
///
/// * Free tools share one monthly allowance of ad-free uses. Once it is used
///   up, a short ad plays while the file is being made.
/// * Premium tools need SnapSpec Pro, or one rewarded ad per file (watched
///   before the file is made).
enum ToolId {
  /// Exam presets, Compress PDF, Resize photo to KB and Signature cleaner
  /// (all run through the Studio editor).
  studio,
  scan,
  imagesToPdf,
  merge,
  split,
  pdfToImages,
  convert,
  straighten,
  removeBackground,
  passportPhoto,
  fillSign,
  redact,
  watermark,
  unlock,
  organise,
  ocr,
}

enum ToolTier { free, premium }

const Set<ToolId> premiumTools = {
  ToolId.removeBackground,
  ToolId.passportPhoto,
  ToolId.fillSign,
  ToolId.redact,
  ToolId.watermark,
  ToolId.unlock,
  ToolId.organise,
  ToolId.ocr,
};

extension ToolIdTier on ToolId {
  ToolTier get tier =>
      premiumTools.contains(this) ? ToolTier.premium : ToolTier.free;
  bool get isPremium => tier == ToolTier.premium;
}
