import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_objects.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import 'pdf_compressor_test.dart' show inlineImagePdf, meanGrey, render;

const corpus = 'tool/benchmark/corpus/pdf';

Future<Uint8List> loadVec(String name, int pages) async {
  final f = File('$corpus/$name');
  if (f.existsSync()) return f.readAsBytesSync();
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(
      pageFormat: pdfw.PdfPageFormat.a4,
      build: (_) => pw.Text('Benchmark page ${i + 1} of $pages',
          style: const pw.TextStyle(fontSize: 16)),
    ));
  }
  return d.save();
}

Future<List<String>> pageTexts(Uint8List b) async {
  final d = await PdfDocument.openData(Uint8List.fromList(b));
  try {
    return [
      for (final p in d.pages)
        ((await p.loadText())?.fullText ?? '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
    ];
  } finally {
    await d.dispose();
  }
}

/// A solid red, half-transparent PNG.
Uint8List redPng(int w, int h) {
  final im = img.Image(width: w, height: h, numChannels: 4);
  for (final p in im) {
    p
      ..r = 220
      ..g = 20
      ..b = 20
      ..a = 255;
  }
  // Left half transparent.
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w ~/ 2; x++) {
      im.getPixel(x, y).a = 0;
    }
  }
  return Uint8List.fromList(img.encodePng(im));
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  test('Fill & sign keeps the page text and draws the stamp where asked',
      () async {
    final src = await loadVec('vec_5_a4.pdf', 5);
    final r = await PdfTools.overlayStamps(src, [
      PageStamp(
          pageIndex: 1,
          png: redPng(200, 100),
          left: 0.5,
          top: 0.5,
          width: 0.3,
          height: 0.1),
    ]);
    expect(r.flattened, isFalse);
    expect(await pageTexts(r.bytes), await pageTexts(src));
    // The opaque right half of the stamp is red; the transparent left half
    // shows the page underneath (white here).
    final page = await render(r.bytes, 1, dpi: 72);
    final px = page.getPixel(
        (0.75 * page.width).round(), (0.55 * page.height).round());
    expect(px.r, greaterThan(180));
    expect(px.g, lessThan(80));
    final left = page.getPixel(
        (0.55 * page.width).round(), (0.55 * page.height).round());
    expect(img.getLuminance(left), greaterThan(200));
    // Not bigger than needed: no page was redrawn.
    expect(r.bytes.length, lessThan(src.length + 20000));
  });

  test('a watermark keeps an inline image and the page text', () async {
    final src = inlineImagePdf();
    final before = await render(src, 0, dpi: 72);
    final inlineArea = meanGrey(
        before, 400 / 595, (842 - 610) / 842, 520 / 595, (842 - 520) / 842);
    final out =
        await PdfTools.watermarkPages(src, watermark: 'COPY', opacity: 0.1);
    final after = await render(out, 0, dpi: 72);
    expect(
        meanGrey(
            after, 400 / 595, (842 - 610) / 842, 520 / 595, (842 - 520) / 842),
        closeTo(inlineArea, 12));
    final t = (await pageTexts(out)).single;
    expect(t, contains('Inline image page'));
    expect(t, contains('COPY'));
  });

  test('the same overlay picture on every page is stored once', () async {
    final src = await loadVec('vec_20_a4.pdf', 20);
    final png = redPng(400, 400);
    final r = await PdfTools.overlayStamps(src, [
      for (var i = 0; i < 20; i++)
        PageStamp(pageIndex: i, png: png, left: 0, top: 0, width: 1, height: 1),
    ]);
    final f = PdfFile.parse(r.bytes);
    final images = [
      for (final n in f.objectNumbers)
        if (f.get(n) is PdfStream &&
            (f.get(n) as PdfStream).dict['Subtype'] == const PdfName('Image') &&
            (f.get(n) as PdfStream).dict['SMask'] != null)
          n
    ];
    expect(images, hasLength(1));
    expect(await pageTexts(r.bytes), await pageTexts(src));
  });

  test('stamps land right on rotated pages', () async {
    // A landscape page shown rotated: the stamp's top-left fraction is of
    // the page as shown.
    final content = latin1.encode('BT /F1 20 Tf 50 50 Td (Rotated) Tj ET\n');
    final objs = <List<int>>[
      latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'),
      latin1.encode('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
      latin1.encode(
          '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Rotate 90 '
          '/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>'),
      [
        ...latin1.encode('<< /Length ${content.length} >>\nstream\n'),
        ...content,
        ...latin1.encode('\nendstream'),
      ],
      latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'),
    ];
    final out = BytesBuilder()..add(latin1.encode('%PDF-1.4\n'));
    final offs = <int>[];
    for (var i = 0; i < objs.length; i++) {
      offs.add(out.length);
      out
        ..add(latin1.encode('${i + 1} 0 obj\n'))
        ..add(objs[i])
        ..add(latin1.encode('\nendobj\n'));
    }
    final x = out.length;
    out.add(latin1.encode('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n'));
    for (final o in offs) {
      out.add(latin1.encode('${o.toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(latin1.encode(
        'trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n'));
    final src = out.takeBytes();
    final opaque = img.Image(width: 50, height: 50, numChannels: 4);
    for (final p in opaque) {
      p
        ..r = 0
        ..g = 0
        ..b = 200
        ..a = 255;
    }
    final r = await PdfTools.overlayStamps(src, [
      PageStamp(
          pageIndex: 0,
          png: Uint8List.fromList(img.encodePng(opaque)),
          left: 0.05,
          top: 0.05,
          width: 0.2,
          height: 0.2),
    ]);
    final page = await render(r.bytes, 0, dpi: 72);
    expect(page.width, greaterThan(page.height), reason: 'shown landscape');
    final tl = page.getPixel(
        (0.15 * page.width).round(), (0.15 * page.height).round());
    expect(tl.b, greaterThan(150));
    expect(tl.r, lessThan(60));
    final br = page.getPixel(
        (0.85 * page.width).round(), (0.85 * page.height).round());
    expect(img.getLuminance(br), greaterThan(200));
  });
}
