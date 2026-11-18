import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'binary_kb_compressor.dart';

class PdfShrinkRequest {
  final List<Uint8List> pageImagesBytes;
  final int minKb;
  final int maxKb;
  final int targetDpi;

  const PdfShrinkRequest({
    required this.pageImagesBytes,
    required this.minKb,
    required this.maxKb,
    this.targetDpi = 150,
  });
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
  });

  final int paddedBytesCount;

  double get sizeKb => pdfBytes.lengthInBytes / 1024.0;
}

class PdfShrinker {
  /// True when [raw] is a PDF whose header or trailer declares /Encrypt.
  static bool isEncryptedPdf(Uint8List raw) {
    if (raw.length < 4 ||
        raw[0] != 0x25 ||
        raw[1] != 0x50 ||
        raw[2] != 0x44 ||
        raw[3] != 0x46) {
      return false;
    }
    final sampleLength = raw.length > 8192 ? 8192 : raw.length;
    final headerSample = String.fromCharCodes(raw.sublist(0, sampleLength));
    final trailerSample = raw.length > 8192
        ? String.fromCharCodes(raw.sublist(raw.length - 4096))
        : '';
    return headerSample.contains('/Encrypt') ||
        trailerSample.contains('/Encrypt');
  }

  /// Rebuilds a multi-page scanned document PDF inside an Isolate to fit strictly under maxKb
  static Future<PdfShrinkResult> shrinkPagesToPdf(PdfShrinkRequest req) async {
    final sw = Stopwatch()..start();
    final int maxBytes = req.maxKb * 1024;
    final int minBytes = req.minKb * 1024;

    final result = await Isolate.run(() async {
      // Scale dimensions proportional to targetDpi (A4 @ 150 DPI = 1240 x 1754)
      final int pageW = ((req.targetDpi / 150.0) * 1240).round();
      final int pageH = ((req.targetDpi / 150.0) * 1754).round();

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
      for (final raw in req.pageImagesBytes) {
        if (raw.length < 8) continue;
        img.Image? decoded;
        try {
          decoded = img.decodeImage(raw);
        } catch (_) {
          decoded = null;
        }
        if (decoded != null) {
          final bool isLandscape = decoded.width > decoded.height;
          final int maxW = isLandscape ? pageH : pageW;
          final int maxH = isLandscape ? pageW : pageH;

          if (decoded.width > maxW || decoded.height > maxH) {
            final double scale =
                (maxW / decoded.width) < (maxH / decoded.height)
                    ? (maxW / decoded.width)
                    : (maxH / decoded.height);
            final int targetW = (decoded.width * scale).round();
            final int targetH = (decoded.height * scale).round();
            decodedPages.add(
              img.copyResize(
                decoded,
                width: targetW,
                height: targetH,
                interpolation: img.Interpolation.linear,
              ),
            );
          } else {
            decodedPages.add(decoded);
          }
        }
      }

      if (decodedPages.isEmpty) {
        throw const ShrinkException(
          ShrinkErrorCode.decodeCorrupt,
          'No valid document pages could be decoded. Please select valid JPG or PNG images.',
        );
      }

      // PDF wrapper overhead is approximately 1.5KB per page + 1KB header/catalog
      final int estimatedPdfOverhead = (decodedPages.length * 1536) + 1024;
      final int targetBytesForImages = (maxBytes > estimatedPdfOverhead)
          ? (maxBytes - estimatedPdfOverhead)
          : (maxBytes * 0.8).floor();
      final int targetBytesPerPage =
          (targetBytesForImages / decodedPages.length).floor();

      // Step 1: Fast binary search on the representative page to determine optimal quality
      int low = 10;
      int high = 85;
      int bestQuality = 10;
      final samplePage = decodedPages.first;

      while (low <= high) {
        final int mid = (low + high) >> 1;
        final sampleJpg = img.encodeJpg(samplePage, quality: mid);
        if (sampleJpg.length <= targetBytesPerPage) {
          bestQuality = mid;
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }

      // Step 2: Assemble PDF with determined best quality
      Future<Uint8List> buildPdfWithQuality(List<img.Image> pages, int q,
          [String? padding]) async {
        final doc = pw.Document(producer: 'SnapSpec', keywords: padding);
        for (final pageImg in pages) {
          final compressedJpg = Uint8List.fromList(
            img.encodeJpg(pageImg, quality: q),
          );
          final memImg = pw.MemoryImage(compressedJpg);
          final bool isLandscape = pageImg.width > pageImg.height;
          doc.addPage(
            pw.Page(
              pageFormat:
                  isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
              margin: pw.EdgeInsets.zero,
              build: (_) => pw.Center(
                child: pw.Image(memImg, fit: pw.BoxFit.contain),
              ),
            ),
          );
        }
        return await doc.save();
      }

      List<img.Image> currentPages = decodedPages;
      Uint8List candidateBytes =
          await buildPdfWithQuality(currentPages, bestQuality);

      // Edge case safeguard 1: If total size still exceeds maxBytes, step down quality
      while (candidateBytes.lengthInBytes > maxBytes && bestQuality > 10) {
        bestQuality = (bestQuality * 0.75).round();
        if (bestQuality < 10) bestQuality = 10;
        candidateBytes = await buildPdfWithQuality(currentPages, bestQuality);
        if (bestQuality == 10) break;
      }

      // Edge case safeguard 2: If still exceeding maxBytes at quality 10, progressively downscale page dimensions
      bool downscaled = false;
      while (candidateBytes.lengthInBytes > maxBytes &&
          currentPages.first.width > 200) {
        downscaled = true;
        currentPages = currentPages
            .map(
              (p) => img.copyResize(
                p,
                width: (p.width * 0.75).round(),
                height: (p.height * 0.75).round(),
                interpolation: img.Interpolation.linear,
              ),
            )
            .toList();
        candidateBytes = await buildPdfWithQuality(currentPages, bestQuality);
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

      // ...then pad the document Info dictionary (valid PDF metadata, no
      // trailing garbage after %%EOF) until the file lands inside the window.
      int padded = 0;
      if (candidateBytes.lengthInBytes < minBytes) {
        final rng = Random(42);
        const alphabet =
            'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
        final int targetBytes = minBytes + ((maxBytes - minBytes) ~/ 4);
        final pad = StringBuffer();
        for (int attempt = 0;
            attempt < 8 && candidateBytes.lengthInBytes < minBytes;
            attempt++) {
          final int deficit = targetBytes - candidateBytes.lengthInBytes;
          for (int i = 0; i < deficit; i++) {
            pad.writeCharCode(
                alphabet.codeUnitAt(rng.nextInt(alphabet.length)));
          }
          final trial = await buildPdfWithQuality(
              currentPages, bestQuality, pad.toString());
          if (trial.lengthInBytes > maxBytes) break;
          candidateBytes = trial;
          padded = pad.length;
        }
      }

      return (candidateBytes, decodedPages.length, bestQuality, padded);
    });

    sw.stop();
    return PdfShrinkResult(
      pdfBytes: result.$1,
      pageCount: result.$2,
      appliedJpegQuality: result.$3,
      durationMs: sw.elapsedMilliseconds,
      paddedBytesCount: result.$4,
    );
  }
}
