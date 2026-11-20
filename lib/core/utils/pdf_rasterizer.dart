import 'dart:typed_data';

import 'package:printing/printing.dart';

import 'binary_kb_compressor.dart';
import 'pdf_shrinker.dart';

/// Converts an uploaded PDF into page images (PNG) so the image and PDF
/// shrink engines can process it. Uses the platform PDF renderer (PDFium /
/// PdfRenderer) via `printing`.
class PdfRasterizer {
  static const int maxPages = 20;

  /// Highest DPI pages are rendered at (memory guard).
  static const double maxDpi = 200;

  static Future<List<Uint8List>> rasterize(
    Uint8List pdfBytes, {
    double dpi = 150,
    int pageLimit = maxPages,
  }) async {
    if (PdfShrinker.isEncryptedPdf(pdfBytes)) {
      throw const ShrinkException(
        ShrinkErrorCode.pdfEncrypted,
        'PDF is password-protected or encrypted. Please remove password encryption before shrinking.',
      );
    }

    final pages = <Uint8List>[];
    try {
      // Cap the render resolution: each page becomes a full bitmap in memory.
      // 200 DPI keeps small print sharp; the shrink engine scales from there.
      final renderDpi = dpi > maxDpi ? maxDpi : dpi;
      await for (final raster in Printing.raster(pdfBytes, dpi: renderDpi)) {
        pages.add(await raster.toPng());
        if (pages.length >= pageLimit) break;
      }
    } catch (e) {
      throw ShrinkException(
        ShrinkErrorCode.decodeCorrupt,
        'Could not read this PDF ($e). Try re-saving or scanning it again.',
      );
    }

    if (pages.isEmpty) {
      throw const ShrinkException(
        ShrinkErrorCode.decodeCorrupt,
        'This PDF has no readable pages.',
      );
    }
    return pages;
  }
}
