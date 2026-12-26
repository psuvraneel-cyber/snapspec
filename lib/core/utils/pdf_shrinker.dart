import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../pdf/pdf_compressor.dart';
import '../pdf/pdf_objects.dart';
import 'binary_kb_compressor.dart';
import 'image_quality.dart';

class PdfShrinkRequest {
  final List<Uint8List> pageImagesBytes;
  final int minKb;
  final int maxKb;
  final int targetDpi;
  final PdfPageFormat? pageFormat;
  final bool fitImageToPage;

  const PdfShrinkRequest({
    required this.pageImagesBytes,
    required this.minKb,
    required this.maxKb,
    this.targetDpi = 150,
    this.pageFormat,
    this.fitImageToPage = false,
    this.cleanPageIndexes = const {},
  });

  /// Pages (by index in [pageImagesBytes]) that are phone photos of paper
  /// and get the "scanner look": shadows flattened, paper made white.
  final Set<int> cleanPageIndexes;
}

class PdfShrinkResult {
  final Uint8List pdfBytes;
  final int pageCount;
  final int appliedJpegQuality;
  final int durationMs;

  const PdfShrinkResult({
    required this.pdfBytes,
    required this.pageCount,
    required this.appliedJpegQuality,
    required this.durationMs,
    this.paddedBytesCount = 0,
    this.skippedPages = 0,
    this.qualityWarnings = const [],
  });

  final int paddedBytesCount;

  /// Input pages that could not be decoded and are NOT in the PDF.
  final int skippedPages;

  /// Plain-English warnings about visible quality (see [ShrinkResult]).
  final List<String> qualityWarnings;

  double get sizeKb => pdfBytes.lengthInBytes / 1024.0;
}

class PdfShrinker {
  /// True when [raw] is a PDF whose header or trailer declares /Encrypt.
  static bool isEncryptedPdf(Uint8List raw) {
    if (raw.length < 5 ||
        raw[0] != 0x25 ||
        raw[1] != 0x50 ||
        raw[2] != 0x44 ||
        raw[3] != 0x46 ||
        raw[4] != 0x2D) {
      return false;
    }
    try {
      PdfFile.parse(raw);
      return false;
    } on PdfObjectsException catch (e) {
      if (e.message == 'encrypted') return true;
    } catch (_) {
      // Truncated or partial header sample: fall back cleanly below.
    }
    final sampleLength = raw.length > 8192 ? 8192 : raw.length;
    final headerSample = String.fromCharCodes(raw.sublist(0, sampleLength));
    final trailerSample = raw.length > 8192
        ? String.fromCharCodes(raw.sublist(raw.length - 8192))
        : '';
    // Ignore binary stream payloads so ASCII bytes in embedded images never
    // trigger a false positive.
    final stripStreams = RegExp(r'stream[\r\n][\s\S]*?(?:endstream|$)');
    final safeHeader = headerSample.replaceAll(stripStreams, ' ');
    final safeTrailer = trailerSample.replaceAll(stripStreams, ' ');
    return safeHeader.contains('/Encrypt') || safeTrailer.contains('/Encrypt');
  }

  /// Rebuilds a multi-page scanned document PDF inside an Isolate to fit strictly under maxKb
  static Future<PdfShrinkResult> shrinkPagesToPdf(PdfShrinkRequest req) async {
    final sw = Stopwatch()..start();
    final int maxBytes = req.maxKb * 1024;
    final int minBytes = req.minKb * 1024;

    final result = await Isolate.run(() async {
      // Scale dimensions proportional to targetDpi and requested page format
      // (A4 @ 150 DPI = 1240 x 1754; US Letter @ 150 DPI = 1275 x 1650).
      final baseFmt = req.pageFormat ?? PdfPageFormat.a4;
      final portraitBase =
          baseFmt.width > baseFmt.height ? baseFmt.portrait : baseFmt;
      final int pageW = req.fitImageToPage
          ? ((req.targetDpi / 150.0) * 1240).round()
          : (portraitBase.width * req.targetDpi / 72.0).round();
      final int pageH = req.fitImageToPage
          ? ((req.targetDpi / 150.0) * 1754).round()
          : (portraitBase.height * req.targetDpi / 72.0).round();

      if (req.pageImagesBytes.isEmpty) {
        throw const ShrinkException(
          ShrinkErrorCode.decodeCorrupt,
          'No document pages provided. Please select valid document images.',
        );
      }

      // Check for encrypted/password-protected PDFs before processing
      for (final raw in req.pageImagesBytes) {
        if (isEncryptedPdf(raw)) {
          throw const ShrinkException(
            ShrinkErrorCode.pdfEncrypted,
            'PDF is password-protected or encrypted. Please remove password encryption before shrinking.',
          );
        }
      }

      final decodedPages = <img.Image>[];
      int skipped = 0;
      for (var index = 0; index < req.pageImagesBytes.length; index++) {
        final raw = req.pageImagesBytes[index];
        img.Image? decoded;
        if (raw.length >= 8) {
          try {
            decoded = img.decodeImage(raw);
          } catch (_) {
            decoded = null;
          }
        }
        if (decoded == null) {
          skipped++;
          continue;
        }
        if (req.cleanPageIndexes.contains(index)) {
          decoded = ImageQuality.cleanDocument(
              ImageQuality.limitLongSide(decoded, 2400));
        }
        decodedPages.add(ImageQuality.rgb8(decoded));
      }

      if (decodedPages.isEmpty) {
        throw const ShrinkException(
          ShrinkErrorCode.decodeCorrupt,
          'No valid document pages could be decoded. Please select valid JPG or PNG images.',
        );
      }

      // Text-only pages compress far better without colour noise.
      final bool grey =
          decodedPages.every((p) => ImageQuality.colourfulness(p) < 8);

      // Fit pages inside the A4 box at [scale] x the target DPI, resizing
      // only the sample pages while searching for scale/quality and building
      // the full page list once for the winning scale.
      final sampleIdx = <int>{
        0,
        decodedPages.length ~/ 2,
        decodedPages.length - 1,
      }.toList();
      final sampleCache = <double, Map<int, img.Image>>{};

      img.Image fitPage(img.Image d, double scale) {
        final bool landscape = d.width > d.height;
        final int maxW = ((landscape ? pageH : pageW) * scale).round();
        final int maxH = ((landscape ? pageW : pageH) * scale).round();
        var page = d;
        if (d.width > maxW || d.height > maxH) {
          final double k = (maxW / d.width) < (maxH / d.height)
              ? maxW / d.width
              : maxH / d.height;
          page = ImageQuality.resize(
            d,
            (d.width * k).round().clamp(1, maxW),
            (d.height * k).round().clamp(1, maxH),
          );
        }
        return grey ? ImageQuality.toGrey(page) : page;
      }

      Map<int, img.Image> samplesAt(double scale) => sampleCache.putIfAbsent(
            scale,
            () =>
                {for (final i in sampleIdx) i: fitPage(decodedPages[i], scale)},
          );

      List<img.Image> buildPagesAt(double scale) {
        final cached = sampleCache.remove(scale);
        sampleCache.clear();
        return [
          for (var i = 0; i < decodedPages.length; i++)
            cached?[i] ?? fitPage(decodedPages[i], scale),
        ];
      }

      // PDF wrapper overhead is approximately 1.5KB per page + 1KB header/catalog
      final int estimatedPdfOverhead = (decodedPages.length * 1536) + 1024;
      final int targetBytesForImages = (maxBytes > estimatedPdfOverhead)
          ? (maxBytes - estimatedPdfOverhead)
          : (maxBytes * 0.8).floor();

      Uint8List jpg(img.Image page, int q) => Uint8List.fromList(
          img.encodeJpg(page, quality: q, chroma: img.JpegChroma.yuv420));

      // Estimate the best quality for a given scale from up to 3 samples
      // (first, middle, last), extrapolated to the whole document.
      int estimateQuality(double scale) {
        final samples = samplesAt(scale).values;
        int low = 10, high = 85, best = 10;
        while (low <= high) {
          final int mid = (low + high) >> 1;
          var sample = 0;
          for (final s in samples) {
            sample += jpg(s, mid).length;
          }
          final projected = sample * decodedPages.length / samples.length;
          if (projected <= targetBytesForImages) {
            best = mid;
            low = mid + 1;
          } else {
            high = mid - 1;
          }
        }
        return best;
      }

      // Step 1: Prefer fewer pixels over ugly compression. A page at 85 % of
      // the DPI with clean JPEG looks far better than full DPI at quality 15.
      const minGoodQuality = 50;
      double scale = 1.0;
      int bestQuality = estimateQuality(scale);
      for (final s in const [0.85, 0.72, 0.6]) {
        if (bestQuality >= minGoodQuality) break;
        final q = estimateQuality(s);
        if (q > bestQuality) {
          scale = s;
          bestQuality = q;
        }
      }

      // Step 2: Assemble PDF with determined best quality
      Future<Uint8List> buildPdfWithQuality(
          List<img.Image> pages, int q) async {
        final doc =
            pw.Document(version: PdfVersion.pdf_1_4, producer: 'SnapSpec');
        for (final pageImg in pages) {
          final compressedJpg = jpg(pageImg, q);
          final memImg = pw.MemoryImage(compressedJpg);
          final bool isLandscape = pageImg.width > pageImg.height;
          final PdfPageFormat pageFormat;
          if (req.fitImageToPage) {
            pageFormat = PdfPageFormat(
              pageImg.width * 72.0 / req.targetDpi,
              pageImg.height * 72.0 / req.targetDpi,
            );
          } else {
            final base = req.pageFormat ?? PdfPageFormat.a4;
            pageFormat = isLandscape
                ? (base.width < base.height ? base.landscape : base)
                : (base.width > base.height ? base.portrait : base);
          }
          doc.addPage(
            pw.Page(
              pageFormat: pageFormat,
              margin: pw.EdgeInsets.zero,
              build: (_) => pw.Center(
                child: pw.Image(memImg, fit: pw.BoxFit.contain),
              ),
            ),
          );
        }
        return await doc.save();
      }

      List<img.Image> currentPages = buildPagesAt(scale);
      Uint8List candidateBytes =
          await buildPdfWithQuality(currentPages, bestQuality);

      // Edge case safeguard 1a: Trim quality gently down to minGoodQuality first
      // so readability is preserved before downscaling resolution.
      while (candidateBytes.lengthInBytes > maxBytes &&
          bestQuality > minGoodQuality) {
        bestQuality = max(minGoodQuality, (bestQuality * 0.8).round());
        candidateBytes = await buildPdfWithQuality(currentPages, bestQuality);
      }

      // Edge case safeguard 1b: Downscale remaining oversized pages before
      // pushing JPEG quality below readable bounds.
      bool downscaled = false;
      for (int step = 0;
          step < 12 &&
              candidateBytes.lengthInBytes > maxBytes &&
              currentPages.any((p) => p.width > 200 && p.height > 200);
          step++) {
        downscaled = true;
        currentPages = currentPages
            .map(
              (p) => (p.width > 200 && p.height > 200)
                  ? ImageQuality.resize(
                      p,
                      max(1, (p.width * 0.75).round()),
                      max(1, (p.height * 0.75).round()),
                    )
                  : p,
            )
            .toList();
        candidateBytes = await buildPdfWithQuality(currentPages, bestQuality);
      }

      // Edge case safeguard 2: Last-resort JPEG quality reduction down to 10.
      while (candidateBytes.lengthInBytes > maxBytes && bestQuality > 10) {
        bestQuality = max(10, (bestQuality * 0.75).round());
        candidateBytes = await buildPdfWithQuality(currentPages, bestQuality);
        if (bestQuality == 10) break;
      }

      // Edge case safeguard 3: Below minKb (e.g. clean single-page scans).
      // First spend the spare budget on image quality...
      if (candidateBytes.lengthInBytes < minBytes && !downscaled) {
        while (candidateBytes.lengthInBytes < minBytes && bestQuality < 95) {
          final int nextQ = (bestQuality + 10).clamp(10, 95);
          final trial = await buildPdfWithQuality(currentPages, nextQ);
          if (trial.lengthInBytes > maxBytes) break;
          bestQuality = nextQ;
          candidateBytes = trial;
        }
      }

      // ...then append a valid unreferenced incremental update stream (no junk
      // Info /Keywords noise and no trailing garbage after %%EOF).
      int padded = 0;
      if (candidateBytes.lengthInBytes < minBytes) {
        final int targetBytes = minBytes + ((maxBytes - minBytes) ~/ 4);
        final Uint8List? withPad =
            PdfCompressor.padPdf(candidateBytes, targetBytes);
        if (withPad != null && withPad.lengthInBytes <= maxBytes) {
          padded = withPad.lengthInBytes - candidateBytes.lengthInBytes;
          candidateBytes = withPad;
        }
      }

      final warnings = <String>[];
      if (skipped > 0) {
        warnings.add(skipped == 1
            ? "1 page couldn't be read and was left out."
            : "$skipped pages couldn't be read and were left out.");
      }
      if (bestQuality < 40 || downscaled) {
        warnings.add('The size limit forced heavy compression, so small text '
            'may be hard to read. Open the PDF and check every page, or upload '
            'fewer pages.');
      }

      return (
        candidateBytes,
        decodedPages.length,
        bestQuality,
        padded,
        skipped,
        warnings,
      );
    });

    sw.stop();
    return PdfShrinkResult(
      pdfBytes: result.$1,
      pageCount: result.$2,
      appliedJpegQuality: result.$3,
      durationMs: sw.elapsedMilliseconds,
      paddedBytesCount: result.$4,
      skippedPages: result.$5,
      qualityWarnings: result.$6,
    );
  }
}
