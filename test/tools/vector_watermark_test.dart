import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// Text PDF whose pages say "Body text page N" near the top.
Future<Uint8List> textPdf(int pages,
    {pdfw.PdfPageFormat format = pdfw.PdfPageFormat.a4}) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(
        pageFormat: format,
        build: (_) => pw.Align(
            alignment: pw.Alignment.topLeft,
            child: pw.Text('Body text page ${i + 1}',
                style: const pw.TextStyle(fontSize: 20)))));
  }
  return d.save();
}

Future<List<String>> texts(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return [for (final p in d.pages) (await p.loadText())?.fullText ?? ''];
  } finally {
    await d.dispose();
  }
}

/// Page [i] as shown (rotation applied), 72 DPI.
Future<img.Image> render(Uint8List pdf, int i) async => img
    .decodeJpg((await PdfTools.renderPages(pdf, dpi: 72, pages: [i])).first)!;

/// Dark pixels (luma < [below]) inside a fractional region.
List<(int, int)> dark(img.Image im, double x0, double y0, double x1, double y1,
    {int below = 160}) {
  final out = <(int, int)>[];
  for (var y = (y0 * im.height).round(); y < (y1 * im.height).round(); y++) {
    for (var x = (x0 * im.width).round(); x < (x1 * im.width).round(); x++) {
      if (img.getLuminance(im.getPixel(x, y)) < below) out.add((x, y));
    }
  }
  return out;
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  test('keeps the original text, adds selectable watermark and numbers',
      () async {
    final src = await textPdf(3);
    final out = await PdfTools.watermarkPages(src,
        watermark: 'CONFIDENTIAL', pageNumbers: true);
    final t = await texts(out);
    expect(t, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(t[i], contains('Body text page ${i + 1}'));
      expect(t[i], contains('CONFIDENTIAL'));
      expect(t[i], contains('Page ${i + 1} of 3'));
    }
    // Vector text, not page images: the file stays small.
    expect(out.length, lessThan(src.length * 3 + 20000));
  });

  test('watermark is visible but faint in the middle of the page', () async {
    final src = await textPdf(1);
    final before = await render(src, 0);
    final after = await render(
        await PdfTools.watermarkPages(src, watermark: 'DRAFT COPY'), 0);
    final grey = dark(after, 0.2, 0.35, 0.8, 0.65, below: 250);
    expect(dark(before, 0.2, 0.35, 0.8, 0.65, below: 250), isEmpty);
    expect(grey.length, greaterThan(200));
    // 18 % opacity: no near-black pixels.
    expect(dark(after, 0.2, 0.35, 0.8, 0.65, below: 120), isEmpty);
  });

  for (final (label, format, turns) in [
    ('portrait', pdfw.PdfPageFormat.a4, 0),
    ('landscape', pdfw.PdfPageFormat.a4.landscape, 0),
    ('rotated 90°', pdfw.PdfPageFormat.a4, 1),
    ('rotated 180°', pdfw.PdfPageFormat.a4, 2),
    ('rotated 270°', pdfw.PdfPageFormat.a4, 3),
  ]) {
    test('page number sits bottom centre ($label)', () async {
      var src = await textPdf(2, format: format);
      if (turns > 0) {
        src = await PdfTools.organize(
            src, [PageEdit(0, turns), PageEdit(1, turns)]);
      }
      final out =
          await PdfTools.watermarkPages(src, pageNumbers: true, ofTotal: false);
      final before = await render(src, 1);
      final im = await render(out, 1);
      // Only pixels the page number added (the body text can be shown at
      // the bottom too when the page is rotated 180°).
      bool added((int, int) p) =>
          img.getLuminance(before.getPixel(p.$1, p.$2)) >= 160;
      final band = dark(im, 0.0, 0.9, 1.0, 1.0).where(added).toList();
      expect(band, isNotEmpty, reason: 'number in the bottom band');
      final cx = band.map((p) => p.$1).reduce((a, b) => a + b) / band.length;
      expect(cx / im.width, closeTo(0.5, 0.03));
      // ...and nowhere else on the page.
      expect(dark(im, 0.0, 0.0, 1.0, 0.9).where(added), isEmpty);
    });
  }

  test('only Latin text can be drawn as vector text', () async {
    expect(PdfTools.vectorTextSupported('Café – draft'), isTrue); // en dash
    expect(PdfTools.vectorTextSupported('Café draft'), isTrue);
    expect(PdfTools.vectorTextSupported('Ελληνικά'), isFalse);
    expect(PdfTools.vectorTextSupported('गोपनीय'), isFalse);
    expect(
        () async =>
            PdfTools.watermarkPages(await textPdf(1), watermark: 'गोपनीय'),
        throwsArgumentError);
  });

  test('accents and keyboard punctuation are drawn as real text', () async {
    final src = await textPdf(1);
    for (final s in [
      'Café über naïve Grüße',
      'Don’t copy',
      '“Draft” – €5 … • ™ —',
    ]) {
      final out = await PdfTools.watermarkPages(src, watermark: s);
      final t = (await texts(out)).single.replaceAll(RegExp(r'\s+'), ' ');
      expect(t, contains(s));
    }
  });

  test('asks for something to add', () async {
    await expectLater(PdfTools.watermarkPages(await textPdf(1)),
        throwsA(isA<PdfToolException>()));
  });
}
