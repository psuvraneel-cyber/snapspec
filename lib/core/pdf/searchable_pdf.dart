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
        img.Image? d;
        try {
          d = img.decodeImage(pages[i].imageBytes);
        } catch (_) {
          d = null;
        }
        if (d == null) {
          throw PdfToolException('Page ${i + 1} could not be read.');
        }
        var im = ImageQuality.rgb8(d);
        final srcW = im.width.toDouble(), srcH = im.height.toDouble();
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
        if (im.width > maxW || im.height > maxH) {
          final s = math.min(maxW / im.width, maxH / im.height);
          im = ImageQuality.resize(im, math.max(1, (im.width * s).round()),
              math.max(1, (im.height * s).round()));
        }
        final jpg = Uint8List.fromList(img.encodeJpg(im,
            quality: jpegQuality, chroma: img.JpegChroma.yuv420));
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
                        style: const pw.TextStyle(
                            renderingMode: pdfw.PdfTextRenderingMode.invisible),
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
