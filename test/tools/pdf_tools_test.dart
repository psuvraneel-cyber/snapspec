import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/page_ranges.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// A real PDF whose pages say "<label> page N" (selectable text).
Future<Uint8List> textPdf(String label, int pages,
    {pdfw.PdfPageFormat format = pdfw.PdfPageFormat.a4}) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(
        pageFormat: format,
        build: (_) => pw.Text('$label page ${i + 1}',
            style: const pw.TextStyle(fontSize: 28))));
  }
  return d.save();
}

/// Text of every page, to prove content and order survive.
Future<List<String>> pageTexts(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return [
      for (final p in d.pages) ((await p.loadText())?.fullText ?? '').trim()
    ];
  } finally {
    await d.dispose();
  }
}

Future<List<PdfPageRotation>> rotations(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return [for (final p in d.pages) p.rotation];
  } finally {
    await d.dispose();
  }
}

Uint8List jpeg(int w, int h, {int r = 200, int g = 60, int b = 60}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  group('PageRanges', () {
    test('parses single pages, ranges, open ends and keeps typed order', () {
      expect(PageRanges.parse('1-3, 5', 6), [0, 1, 2, 4]);
      expect(PageRanges.parse('4-', 6), [3, 4, 5]);
      expect(PageRanges.parse('-2', 6), [0, 1]);
      expect(PageRanges.parse('3,1', 6), [2, 0]);
      expect(PageRanges.parse('2, 2, 1-2', 6), [1, 0]);
      expect(PageRanges.parse(' 1 – 2 ', 6), [0, 1]); // en dash, spaces
      expect(PageRanges.parse('1,,2,', 6), [0, 1]);
    });

    test('rejects bad input with a clear message', () {
      for (final bad in ['', 'abc', '0', '7', '3-1', '1-2-3', ',']) {
        expect(() => PageRanges.parse(bad, 6), throwsFormatException,
            reason: bad);
      }
      expect(
          () => PageRanges.parse('9', 6),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('has 6 pages'))));
      expect(() => PageRanges.parse('1', 0), throwsFormatException);
    });

    test('chunks and labels', () {
      expect(PageRanges.chunks(5, 2), [
        [0, 1],
        [2, 3],
        [4]
      ]);
      expect(PageRanges.chunks(3, 5), [
        [0, 1, 2]
      ]);
      expect(() => PageRanges.chunks(3, 0), throwsFormatException);
      expect(PageRanges.label([0, 1, 2, 4, 6, 7]), '1-3, 5, 7-8');
      expect(PageRanges.label([3]), '4');
      expect(PageRanges.label([]), '');
    });
  });

  group('PdfTools', () {
    test('merge keeps every page, in order, with selectable text', () async {
      final out =
          await PdfTools.merge([await textPdf('A', 2), await textPdf('B', 3)]);
      expect(await pageTexts(out),
          ['A page 1', 'A page 2', 'B page 1', 'B page 2', 'B page 3']);
    });

    test('merge needs two PDFs and rejects non-PDFs and damaged files',
        () async {
      final a = await textPdf('A', 1);
      expect(() => PdfTools.merge([a]), throwsA(isA<PdfToolException>()));
      expect(
          () => PdfTools.merge([a, jpeg(10, 10)], names: ['a.pdf', 'b.jpg']),
          throwsA(isA<PdfToolException>()
              .having((e) => e.message, 'message', contains('b.jpg'))));
      final broken = Uint8List.fromList([...'%PDF-1.7\n'.codeUnits, 1, 2, 3]);
      expect(
          () => PdfTools.merge([a, broken]), throwsA(isA<PdfToolException>()));
    });

    test('organize reorders, deletes and rotates pages', () async {
      final src = await textPdf('P', 4);
      final out = await PdfTools.organize(src, const [
        PageEdit(3),
        PageEdit(0, 1),
        PageEdit(2, 2),
      ]);
      // Text read from a rotated page may come back in a different word
      // order, so compare the words of each page.
      List<String> words(String t) => (t.split(RegExp(r'\s+'))..sort());
      final texts = await pageTexts(out);
      expect(texts.map(words).toList(), [
        words('P page 4'),
        words('P page 1'),
        words('P page 3'),
      ]);
      expect(await rotations(out), [
        PdfPageRotation.none,
        PdfPageRotation.clockwise90,
        PdfPageRotation.clockwise180,
      ]);
      // Rotating four times is a full turn.
      expect(const PageEdit(0, 3).rotated().quarterTurns, 0);
    });

    test('organize rejects empty selections and missing pages', () async {
      final src = await textPdf('P', 2);
      expect(() => PdfTools.organize(src, const []),
          throwsA(isA<PdfToolException>()));
      expect(() => PdfTools.organize(src, const [PageEdit(5)]),
          throwsA(isA<PdfToolException>()));
    });

    test('split by ranges and by chunks', () async {
      final src = await textPdf('S', 5);
      final parts = await PdfTools.split(src, [
        PageRanges.parse('1-2', 5),
        PageRanges.parse('5', 5),
      ]);
      expect(parts, hasLength(2));
      expect(await pageTexts(parts[0]), ['S page 1', 'S page 2']);
      expect(await pageTexts(parts[1]), ['S page 5']);

      final chunks = await PdfTools.split(src, PageRanges.chunks(5, 2));
      expect(chunks.map((c) => c.length), everyElement(greaterThan(0)));
      expect([for (final c in chunks) (await pageTexts(c)).length], [2, 2, 1]);
      expect(() => PdfTools.split(src, []), throwsA(isA<PdfToolException>()));
    });

    test('pageCount and pageSizes report the real document', () async {
      final src = await textPdf('Z', 3, format: pdfw.PdfPageFormat.letter);
      expect(await PdfTools.pageCount(src), 3);
      final sizes = await PdfTools.pageSizes(src);
      expect(sizes.first.width, closeTo(612, 0.5));
      expect(sizes.first.height, closeTo(792, 0.5));
    });

    test('renderPages gives one JPEG per page at the requested DPI', () async {
      final src = await textPdf('R', 2);
      final pages = await PdfTools.renderPages(src, dpi: 72);
      expect(pages, hasLength(2));
      final first = img.decodeJpg(pages.first)!;
      expect(first.width, closeTo(595, 1));
      expect(first.height, closeTo(842, 1));
      // White page with dark text: mostly white, some dark pixels.
      final px = first.getPixel(5, 5);
      expect(px.r, greaterThan(240));
      final only2 = await PdfTools.renderPages(src, dpi: 50, pages: [1]);
      expect(only2, hasLength(1));
      expect(() => PdfTools.renderPages(src, pages: [7]),
          throwsA(isA<PdfToolException>()));
    });

    test('render is capped for huge pages', () async {
      final big = await textPdf('Big', 1,
          format: const pdfw.PdfPageFormat(72 * 60, 72 * 40)); // 60 x 40 in
      final r = await PdfTools.renderPages(big, dpi: 300);
      final im = img.decodeJpg(r.first)!;
      expect(im.width, lessThanOrEqualTo(PdfTools.maxRenderSide));
      expect(im.height, lessThanOrEqualTo(PdfTools.maxRenderSide));
    });

    test('thumbnail is small PNG', () async {
      final t =
          await PdfTools.thumbnail(await textPdf('T', 1), 0, maxSide: 200);
      final im = img.decodePng(t)!;
      expect(im.height, lessThanOrEqualTo(200));
    });

    test('imagesToPdf: one page per image, orientation follows the image',
        () async {
      final out = await PdfTools.imagesToPdf(
          [jpeg(800, 1200), jpeg(1200, 800), jpeg(400, 400)],
          size: PdfPageSize.letter);
      final sizes = await PdfTools.pageSizes(out);
      expect(sizes, hasLength(3));
      expect(sizes[0].width, closeTo(612, 0.5)); // portrait Letter
      expect(sizes[1].width, closeTo(792, 0.5)); // landscape Letter
      final fit = await PdfTools.imagesToPdf([jpeg(400, 200)],
          size: PdfPageSize.fitImage);
      final s = (await PdfTools.pageSizes(fit)).single;
      expect(s.width / s.height, closeTo(2, 0.01));
      expect(() => PdfTools.imagesToPdf([]), throwsA(isA<PdfToolException>()));
      expect(
          () => PdfTools.imagesToPdf([
                Uint8List.fromList([1, 2, 3])
              ]),
          throwsA(isA<PdfToolException>()));
    });

    test('imagesToPdf keeps the picture (colour survives on the page)',
        () async {
      final out =
          await PdfTools.imagesToPdf([jpeg(600, 800, r: 20, g: 40, b: 200)]);
      final page =
          img.decodeJpg((await PdfTools.renderPages(out, dpi: 30)).first)!;
      final c = page.getPixel(page.width ~/ 2, page.height ~/ 2);
      expect(c.b, greaterThan(150));
      expect(c.r, lessThan(80));
    });

    test('stampPages draws on stamped pages only and keeps others intact',
        () async {
      final src = await textPdf('F', 3);
      // Solid blue square stamp.
      final stampImg = img.Image(width: 50, height: 50, numChannels: 4);
      img.fill(stampImg, color: img.ColorRgba8(0, 0, 255, 255));
      final stamp = Uint8List.fromList(img.encodePng(stampImg));
      final out = await PdfTools.stampPages(src, [
        PageStamp(
            pageIndex: 1,
            png: stamp,
            left: 0.5,
            top: 0.5,
            width: 0.2,
            height: 0.1),
      ]);
      final texts = await pageTexts(out);
      expect(texts, hasLength(3));
      expect(texts[0], 'F page 1'); // untouched: text kept
      expect(texts[2], 'F page 3');
      final sizes = await PdfTools.pageSizes(out);
      expect(sizes[1].width, closeTo(595.28, 0.5)); // same page size
      final page2 = img.decodeJpg(
          (await PdfTools.renderPages(out, dpi: 50, pages: [1])).first)!;
      final inStamp = page2.getPixel(
          (page2.width * 0.6).round(), (page2.height * 0.55).round());
      expect(inStamp.b, greaterThan(180));
      expect(inStamp.r, lessThan(80));
      final outside = page2.getPixel(
          (page2.width * 0.2).round(), (page2.height * 0.9).round());
      expect(outside.r, greaterThan(230));
      expect(() => PdfTools.stampPages(src, const []),
          throwsA(isA<PdfToolException>()));
      expect(
          () => PdfTools.stampPages(src, [
                PageStamp(
                    pageIndex: 9,
                    png: stamp,
                    left: 0,
                    top: 0,
                    width: .1,
                    height: .1)
              ]),
          throwsA(isA<PdfToolException>()));
    });

    test('password-protected PDFs get a clear message', () async {
      // Minimal PDF with an /Encrypt entry in the trailer.
      final enc = Uint8List.fromList(
          '%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[]/Count 0>>endobj\n3 0 obj<</Filter/Standard/V 1/R 2/O(xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx)/U(xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx)/P -4>>endobj\ntrailer<</Root 1 0 R/Encrypt 3 0 R/ID[<00><00>]>>\n%%EOF'
              .codeUnits);
      expect(() => PdfTools.pageCount(enc), throwsA(isA<PdfToolException>()));
    });

    test('resolveFlutterTesterPdfiumPath reads flutter-tester manifest', () {
      final tmp = Directory.systemTemp.createTempSync('snapspec_native_assets');
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      final sep = Platform.pathSeparator;
      final libFile = File('${tmp.path}${sep}libpdfium.so')
        ..writeAsBytesSync(const [0]);
      final manifest =
          File('${tmp.path}${sep}build${sep}native_assets${sep}flutter-tester'
              '${sep}native_assets.json')
            ..createSync(recursive: true)
            ..writeAsStringSync(jsonEncode({
              'format-version': [1, 0, 0],
              'native-assets': {
                'linux_x64': {
                  'package:pdfium_dart/libpdfium': ['absolute', libFile.path],
                },
              },
            }));
      expect(manifest.existsSync(), isTrue);
      final nested = Directory('${tmp.path}${sep}sub')..createSync();
      expect(PdfTools.resolveFlutterTesterPdfiumPath(nested), libFile.path);
    });
  });
}
