import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;

import '../utils/image_quality.dart';
import 'pdf_tools.dart';

/// One line of recognised text, with its box in image pixels.
class OcrLine {
  final String text;
  final double left, top, width, height;
  const OcrLine(this.text, this.left, this.top, this.width, this.height);
}

/// A page image plus the text found on it.
class OcrPage {
  final Uint8List imageBytes;
  final List<OcrLine> lines;
  const OcrPage(this.imageBytes, this.lines);
}

/// Builds PDFs whose pages look like the scans but contain an invisible
/// text layer, so the text can be searched, selected and copied.
class SearchablePdf {
  SearchablePdf._();

  /// The built-in PDF font covers Latin-1 only; other characters are
  /// replaced so the PDF always builds (OCR here is Latin script anyway).
  static String latin1Safe(String s) {
    const map = {
      '‘': "'",
      '’': "'",
      '“': '"',
      '”': '"',
      '–': '-',
      '—': '-',
      '…': '...',
      '•': '*',
      '€': 'EUR',
      ' ': ' ',
      'ﬁ': 'fi',
      'ﬂ': 'fl',
    };
    final b = StringBuffer();
    for (final r in s.runes) {
      final ch = String.fromCharCode(r);
      if (map.containsKey(ch)) {
        b.write(map[ch]);
      } else if (r == 9 || (r >= 32 && r <= 126) || (r >= 160 && r <= 255)) {
        b.write(ch);
      } else {
        b.write('?');
      }
    }
    return b.toString();
  }

  /// Parses a clean JPEG (no EXIF/XMP/IPTC/ICC/Adobe APP14/COM segments before SOS)
  /// and returns its `(width, height)`, or `null` if metadata must be stripped
  /// or re-encoding is needed. Zero pixel decode performed.
  static ({int width, int height})? _cleanJpegDimensions(Uint8List b) {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
    var p = 2;
    int? w, h;
    while (p < b.length) {
      while (p < b.length && b[p] == 0xFF) {
        p++;
      }
      if (p >= b.length) break;
      final m = b[p++];
      if (m == 0x00 || m == 0xD9) break;
      if (m == 0xDA) {
        // Start of scan: clean header if we found valid SOF dimensions.
        return (w != null && h != null && w > 0 && h > 0)
            ? (width: w, height: h)
            : null;
      }
      if (m == 0xD8 || (m >= 0xD0 && m <= 0xD7) || m == 0x01) {
        continue;
      }
      // Reject APP1..APP15 (EXIF, XMP, ICC, Adobe CMYK) and COM comments.
      if ((m >= 0xE1 && m <= 0xEF) || m == 0xFE) return null;
      if (p + 2 > b.length) return null;
      final segLen = (b[p] << 8) | b[p + 1];
      if (segLen < 2 || p + segLen > b.length) return null;
      if ((m >= 0xC0 && m <= 0xC3) && segLen >= 7 && p + 7 < b.length) {
        h = (b[p + 3] << 8) | b[p + 4];
        w = (b[p + 5] << 8) | b[p + 6];
      }
      p += segLen;
    }
    return null;
  }

  /// Counts characters across [pages] that cannot be represented in PDF WinAnsi
  /// and will be replaced with '?' or ASCII approximations in the searchable layer.
  static int countUnsupportedRunes(List<OcrPage> pages) {
    var count = 0;
    for (final p in pages) {
      for (final l in p.lines) {
        final safe = latin1Safe(l.text);
        if (safe.contains('?') && !l.text.contains('?')) {
          count++;
        } else {
          // Count extra '?' introduced by latin1Safe.
          final origQ = '?'.allMatches(l.text).length;
          final safeQ = '?'.allMatches(safe).length;
          if (safeQ > origQ) count += safeQ - origQ;
        }
      }
    }
    return count;
  }

  /// All recognised text as plain text (pages separated by a blank line).
  static String plainText(List<OcrPage> pages) => [
        for (final p in pages) p.lines.map((l) => l.text).join('\n')
      ].join('\n\n');

  static Future<Uint8List> build(List<OcrPage> pages,
      {PdfPageSize size = PdfPageSize.a4, int jpegQuality = 85}) async {
    if (pages.isEmpty) {
      throw const PdfToolException('Add at least one page.');
    }
    return Isolate.run(() async {
      final doc = pw.Document(producer: 'SnapSpec');
      for (var i = 0; i < pages.length; i++) {
        final src = pages[i].imageBytes;
        final cleanDims = _cleanJpegDimensions(src);

        int srcWi;
        int srcHi;
        Uint8List? encodedJpg;
        img.Image? decoded;

        if (cleanDims != null) {
          srcWi = cleanDims.width;
          srcHi = cleanDims.height;
        } else {
          try {
            decoded = img.decodeImage(src);
          } catch (_) {
            decoded = null;
          }
          if (decoded == null) {
            throw PdfToolException('Page ${i + 1} could not be read.');
          }
          srcWi = decoded.width;
          srcHi = decoded.height;
        }

        final srcW = srcWi.toDouble(), srcH = srcHi.toDouble();
        final landscape = srcW > srcH;
        final pageW = size == PdfPageSize.fitImage
            ? srcW * 72 / 200
            : (landscape ? size.heightPt : size.widthPt);
        final pageH = size == PdfPageSize.fitImage
            ? srcH * 72 / 200
            : (landscape ? size.widthPt : size.heightPt);
        // Image is drawn "contain" inside the page: work out where.
        final k = math.min(pageW / srcW, pageH / srcH);
        final drawW = srcW * k, drawH = srcH * k;
        final offX = (pageW - drawW) / 2, offY = (pageH - drawH) / 2;
        final maxW = (pageW * 300 / 72).round(),
            maxH = (pageH * 300 / 72).round();

        if (cleanDims != null && srcWi <= maxW && srcHi <= maxH) {
          // Already a clean JPEG (no EXIF/XMP/APP14/COM) that fits within
          // 300 DPI: embed verbatim without decoding pixels.
          encodedJpg = src;
        } else {
          if (decoded == null) {
            try {
              decoded = img.decodeImage(src);
            } catch (_) {
              decoded = null;
            }
            if (decoded == null) {
              throw PdfToolException('Page ${i + 1} could not be read.');
            }
          }
          var im = decoded.hasAlpha
              ? ImageQuality.flattenOnWhite(decoded)
              : ImageQuality.rgb8(decoded);
          if (im.width > maxW || im.height > maxH) {
            final s = math.min(maxW / im.width, maxH / im.height);
            im = ImageQuality.resize(im, math.max(1, (im.width * s).round()),
                math.max(1, (im.height * s).round()));
          }
          encodedJpg = Uint8List.fromList(img.encodeJpg(im,
              quality: jpegQuality, chroma: img.JpegChroma.yuv420));
        }

        final jpg = encodedJpg;
        final lines = pages[i].lines;
        doc.addPage(pw.Page(
          pageFormat: pdfw.PdfPageFormat(pageW, pageH),
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Stack(children: [
            pw.Positioned(
              left: offX,
              top: offY,
              child: pw.SizedBox(
                  width: drawW,
                  height: drawH,
                  child: pw.Image(pw.MemoryImage(jpg), fit: pw.BoxFit.fill)),
            ),
            for (final l in lines)
              if (l.text.trim().isNotEmpty && l.width > 0 && l.height > 0)
                pw.Positioned(
                  left: offX + l.left * k,
                  top: offY + l.top * k,
                  child: pw.SizedBox(
                    width: l.width * k,
                    height: l.height * k,
                    child: pw.FittedBox(
                      fit: pw.BoxFit.fill,
                      child: pw.Text(
                        latin1Safe(l.text),
                        style: pw.TextStyle(
                          fontSize: math.max(4.0, l.height * k),
                          height: 1.0,
                          renderingMode: pdfw.PdfTextRenderingMode.invisible,
                        ),
                      ),
                    ),
                  ),
                ),
          ]),
        ));
      }
      return doc.save();
    });
  }
}
