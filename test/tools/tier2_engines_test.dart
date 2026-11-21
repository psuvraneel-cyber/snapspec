import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/core/photo/cutout.dart';
import 'package:document_shrinking/core/photo/perspective.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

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

Future<Uint8List> textPdf(List<String> pages) {
  final d = pw.Document();
  for (final t in pages) {
    d.addPage(pw.Page(
        build: (_) => pw.Text(t, style: const pw.TextStyle(fontSize: 30))));
  }
  return d.save();
}

Uint8List blackPng() {
  final im = img.Image(width: 4, height: 4, numChannels: 4);
  img.fill(im, color: img.ColorRgba8(0, 0, 0, 255));
  return Uint8List.fromList(img.encodePng(im));
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  group('Perspective', () {
    test('axis-aligned corners give a plain crop of the same size', () {
      final src = img.Image(width: 400, height: 300);
      img.fill(src, color: img.ColorRgb8(10, 10, 10));
      img.fillRect(src,
          x1: 100,
          y1: 50,
          x2: 299,
          y2: 249,
          color: img.ColorRgb8(250, 250, 250));
      final out = Perspective.warpImage(src, const [
        Pt(100, 50),
        Pt(299, 50),
        Pt(299, 249),
        Pt(100, 249),
      ]);
      expect((out.width, out.height), (200, 200));
      expect(out.getPixel(100, 100).r, greaterThan(240));
      expect(out.getPixel(2, 2).r, greaterThan(200)); // edge still page
    });

    test('a tilted page comes out flat and white', () {
      // White "page" drawn as a trapezoid on a dark table.
      const w = 600, h = 500;
      final src = img.Image(width: w, height: h);
      img.fill(src, color: img.ColorRgb8(30, 25, 20));
      const corners = [Pt(150, 80), Pt(450, 100), Pt(520, 430), Pt(90, 400)];
      bool inside(double x, double y) {
        double side(Pt a, Pt b) =>
            (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
        return side(corners[0], corners[1]) >= 0 &&
            side(corners[1], corners[2]) >= 0 &&
            side(corners[2], corners[3]) >= 0 &&
            side(corners[3], corners[0]) >= 0;
      }

      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (inside(x + 0.5, y + 0.5)) src.setPixelRgb(x, y, 245, 245, 245);
        }
      }
      expect(Perspective.validate(corners, w, h), isNull);
      final out = Perspective.warpImage(src, corners);
      var white = 0, total = 0;
      for (var y = 4; y < out.height - 4; y += 3) {
        for (var x = 4; x < out.width - 4; x += 3) {
          total++;
          if (out.getPixel(x, y).r > 200) white++;
        }
      }
      expect(white / total, greaterThan(0.97), reason: 'table cropped away');
    });

    test('crossed, tiny or outside corners are rejected', () {
      expect(
          Perspective.validate(
              const [Pt(0, 0), Pt(100, 100), Pt(100, 0), Pt(0, 100)], 200, 200),
          contains('cross'));
      expect(
          Perspective.validate(
              const [Pt(10, 10), Pt(12, 10), Pt(12, 12), Pt(10, 12)], 200, 200),
          contains('too small'));
      expect(
          Perspective.validate(
              const [Pt(-50, 0), Pt(100, 0), Pt(100, 100), Pt(0, 100)],
              200,
              200),
          contains('inside'));
      expect(Perspective.validate(const [Pt(0, 0)], 10, 10), isNotNull);
    });

    test('warp() returns a JPEG and reports bad input clearly', () async {
      final src =
          Uint8List.fromList(img.encodeJpg(img.Image(width: 300, height: 400)));
      final jpg =
          await Perspective.warp(src, Perspective.defaultCorners(300, 400));
      expect(img.decodeJpg(jpg), isNotNull);
      expect(
          () => Perspective.warp(Uint8List.fromList([1, 2, 3]),
              Perspective.defaultCorners(10, 10)),
          throwsA(isA<PerspectiveException>()));
      expect(
          () => Perspective.warp(
              src, const [Pt(0, 0), Pt(100, 100), Pt(100, 0), Pt(0, 100)]),
          throwsA(isA<PerspectiveException>()));
    });

    test('output is capped for huge pages', () {
      final (w, h) = Perspective.outputSize(
          const [Pt(0, 0), Pt(9000, 0), Pt(9000, 6000), Pt(0, 6000)]);
      expect(w, lessThanOrEqualTo(Perspective.maxSide));
      expect(w / h, closeTo(1.5, 0.01));
    });
  });

  group('Cutout', () {
    // Left half subject (confidence 1), right half background (0).
    List<double> halfMask(int w, int h) => [
          for (var y = 0; y < h; y++)
            for (var x = 0; x < w; x++) x < w / 2 ? 1.0 : 0.0
        ];
    final photo = () {
      final im = img.Image(width: 80, height: 60);
      img.fill(im, color: img.ColorRgb8(200, 30, 30));
      return Uint8List.fromList(img.encodePng(im));
    }();

    test('transparent PNG keeps the subject and clears the background',
        () async {
      final r = await Cutout.apply(
          imageBytes: photo,
          mask: halfMask(80, 60),
          maskWidth: 80,
          maskHeight: 60);
      expect(r.mime, 'image/png');
      final im = img.decodePng(r.bytes)!;
      expect(im.getPixel(10, 30).a, 255);
      expect(im.getPixel(70, 30).a, 0);
      expect(r.subjectShare, closeTo(0.5, 0.02));
    });

    test('white background JPEG, and a smaller mask is scaled up', () async {
      final r = await Cutout.apply(
          imageBytes: photo,
          mask: halfMask(40, 30),
          maskWidth: 40,
          maskHeight: 30,
          background: CutoutBackground.white);
      expect(r.mime, 'image/jpeg');
      final im = img.decodeJpg(r.bytes)!;
      expect(im.getPixel(70, 30).r, greaterThan(240));
      expect(im.getPixel(70, 30).g, greaterThan(240));
      expect(im.getPixel(10, 30).g, lessThan(80)); // subject still red
    });

    test('soft edges fade between the thresholds', () async {
      final r = await Cutout.apply(
          imageBytes: photo,
          mask: List.filled(80 * 60, 0.5),
          maskWidth: 80,
          maskHeight: 60);
      final a = img.decodePng(r.bytes)!.getPixel(5, 5).a;
      expect(a, inInclusiveRange(100, 155));
    });

    test('no subject, wrong mask or unreadable photo give clear errors',
        () async {
      expect(
          () => Cutout.apply(
              imageBytes: photo,
              mask: List.filled(80 * 60, 0.0),
              maskWidth: 80,
              maskHeight: 60),
          throwsA(isA<CutoutException>()
              .having((e) => e.message, 'm', contains('No clear subject'))));
      expect(
          () => Cutout.apply(
              imageBytes: photo, mask: [1, 1], maskWidth: 80, maskHeight: 60),
          throwsA(isA<CutoutException>()));
      expect(
          () => Cutout.apply(
              imageBytes: Uint8List.fromList([9, 9]),
              mask: [1],
              maskWidth: 1,
              maskHeight: 1),
          throwsA(isA<CutoutException>()));
    });
  });

  group('Unlock PDF', () {
    final locked = File('test/fixtures/locked_secret.pdf').readAsBytesSync();

    test('a protected PDF is detected', () async {
      expect(await PdfTools.needsPassword(locked), isTrue);
      expect(await PdfTools.needsPassword(await textPdf(['open'])), isFalse);
    });

    test('the right password removes protection and keeps the text', () async {
      final open = await PdfTools.unlock(locked, 'secret');
      expect(await PdfTools.needsPassword(open), isFalse);
      expect(await pageTexts(open), ['Secret page one']);
    });

    test('a wrong password is reported, not looped on', () async {
      expect(
          () => PdfTools.unlock(locked, 'nope'),
          throwsA(isA<PdfToolException>()
              .having((e) => e.message, 'm', contains('password isn'))));
      expect(() => PdfTools.unlock(Uint8List.fromList([1, 2, 3]), 'x'),
          throwsA(isA<PdfToolException>()));
    });

    test('other tools ask for the password instead of failing silently',
        () async {
      expect(
          () => PdfTools.pageCount(locked, name: 'locked.pdf'),
          throwsA(isA<PdfToolException>()
              .having((e) => e.message, 'm', contains('password-protected'))));
    });
  });

  group('Redact', () {
    test('redacted text is really gone from the page, other pages untouched',
        () async {
      final src = await textPdf(['Account 12345678', 'Keep me']);
      expect((await pageTexts(src)).first, contains('12345678'));
      final out = await PdfTools.stampPages(src, [
        PageStamp(
            pageIndex: 0,
            png: blackPng(),
            left: 0,
            top: 0,
            width: 1,
            height: 0.3),
      ]);
      final texts = await pageTexts(out);
      expect(texts[0], isNot(contains('12345678')));
      expect(texts[0], isEmpty); // flattened: no extractable text left
      expect(texts[1], 'Keep me');
      // The box is black where the text was.
      final page = img.decodeJpg(
          (await PdfTools.renderPages(out, dpi: 40, pages: [0])).first)!;
      expect(page.getPixel(page.width ~/ 2, 5).r, lessThan(30));
    });
  });

  group('Searchable PDF', () {
    Uint8List scan() {
      final im = img.Image(width: 1240, height: 1754);
      img.fill(im, color: img.ColorRgb8(250, 250, 250));
      return Uint8List.fromList(img.encodeJpg(im, quality: 85));
    }

    test('invisible text layer can be searched and copied', () async {
      final pdf = await SearchablePdf.build([
        OcrPage(scan(), const [
          OcrLine('Invoice number 4471', 100, 120, 700, 60),
          OcrLine('Total due 99.50', 100, 300, 500, 60),
        ]),
        OcrPage(scan(), const [OcrLine('Second page', 100, 100, 400, 50)]),
      ]);
      final t = await pageTexts(pdf);
      expect(t[0], contains('Invoice number 4471'));
      expect(t[0], contains('Total due 99.50'));
      expect(t[1], contains('Second page'));
      // The text is invisible: the rendered page is still blank white.
      final page =
          img.decodeJpg((await PdfTools.renderPages(pdf, dpi: 40)).first)!;
      var dark = 0;
      for (final p in page) {
        if (p.r < 200) dark++;
      }
      expect(dark, 0);
    });

    test('non-Latin-1 characters never break the PDF', () async {
      expect(SearchablePdf.latin1Safe('“Café” – 10 €…'), '"Café" - 10 EUR...');
      expect(SearchablePdf.latin1Safe('名前 ok'), '?? ok');
      final pdf = await SearchablePdf.build([
        OcrPage(
            scan(), const [OcrLine('“Smart” quotes 名前 €5', 50, 50, 600, 40)]),
      ]);
      expect((await pageTexts(pdf)).single, contains('Smart'));
    });

    test('plain text export joins lines and pages', () {
      expect(
          SearchablePdf.plainText([
            OcrPage(Uint8List.fromList([]), [
              const OcrLine('a', 0, 0, 1, 1),
              const OcrLine('b', 0, 0, 1, 1)
            ]),
            OcrPage(Uint8List.fromList([]), [const OcrLine('c', 0, 0, 1, 1)]),
          ]),
          'a\nb\n\nc');
    });

    test('empty input and unreadable pages give clear errors', () async {
      expect(() => SearchablePdf.build([]), throwsA(isA<PdfToolException>()));
      expect(
          () => SearchablePdf.build([
                OcrPage(Uint8List.fromList([1, 2]), const [])
              ]),
          throwsA(isA<PdfToolException>()));
    });
  });
}
