import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_compressor.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// Noisy "photo" that doesn't compress well losslessly.
img.Image photo(int w, int h, int seed) {
  final r = math.Random(seed);
  final im = img.Image(width: w, height: h);
  for (final p in im) {
    final v = (p.x * 255 ~/ w + r.nextInt(60)) % 256;
    p
      ..r = v
      ..g = (p.y * 255 ~/ h + r.nextInt(60)) % 256
      ..b = (v + p.y) % 256;
  }
  return im;
}

/// Pages with text and a big losslessly stored photo (Flate, ~400 DPI).
Future<Uint8List> photoPdf({int pages = 2}) {
  final d = pw.Document(title: 'Photo Title');
  for (var i = 0; i < pages; i++) {
    final png = Uint8List.fromList(img.encodePng(photo(1600, 1200, i)));
    d.addPage(pw.Page(
        build: (_) => pw.Column(children: [
              pw.Text('Report page ${i + 1} with a photo'),
              pw.Image(pw.MemoryImage(png), width: 300, height: 225),
              pw.UrlLink(
                  destination: 'https://example.org/$i',
                  child: pw.Text('link ${i + 1}')),
            ])));
  }
  return d.save();
}

Future<Uint8List> textPdf(int pages) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(build: (_) => pw.Text('Text page ${i + 1}')));
  }
  return d.save();
}

/// Opens [pdf] fully in memory. pdfrx's openData streams files over 1 MB
/// through a cross-isolate callback that can stall on the desktop test
/// build, so tests never use it for big files.
Future<PdfDocument> openMem(Uint8List pdf) => PdfDocument.openCustom(
      read: (buf, pos, size) {
        final n = math.min(size, pdf.length - pos);
        if (n <= 0) return 0;
        buf.setRange(0, n, pdf, pos);
        return n;
      },
      fileSize: pdf.length,
      sourceName: 'mem-${pdf.length}-${identityHashCode(pdf)}',
      maxSizeToCacheOnMemory: pdf.length,
    );

Future<List<String>> texts(Uint8List pdf) async {
  final d = await openMem(pdf);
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

Future<img.Image> render(Uint8List pdf, int page, {int dpi = 50}) async {
  final d = await openMem(pdf);
  try {
    final p = d.pages[page];
    final w = (p.width * dpi / 72).round(), h = (p.height * dpi / 72).round();
    final r = (await p.render(
        width: w,
        height: h,
        fullWidth: w.toDouble(),
        fullHeight: h.toDouble(),
        backgroundColor: 0xFFFFFFFF))!;
    try {
      return img.Image.fromBytes(
              width: r.width,
              height: r.height,
              bytes: Uint8List.fromList(r.pixels).buffer,
              numChannels: 4,
              order: img.ChannelOrder.bgra)
          .convert(numChannels: 3);
    } finally {
      r.dispose();
    }
  } finally {
    await d.dispose();
  }
}

/// Builds a PDF from raw object bodies (1-based), with a correct xref.
Uint8List rawPdf(List<List<int>> objects, {int root = 1}) {
  final out = BytesBuilder()..add(latin1.encode('%PDF-1.4\n'));
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(out.length);
    out
      ..add(latin1.encode('${i + 1} 0 obj\n'))
      ..add(objects[i])
      ..add(latin1.encode('\nendobj\n'));
  }
  final xref = out.length;
  final b =
      StringBuffer('xref\n0 ${objects.length + 1}\n0000000000 65535 f\r\n');
  for (final o in offsets) {
    b.write('${o.toString().padLeft(10, '0')} 00000 n\r\n');
  }
  b.write(
      'trailer\n<< /Size ${objects.length + 1} /Root $root 0 R >>\nstartxref\n$xref\n%%EOF\n');
  out.add(latin1.encode(b.toString()));
  return out.toBytes();
}

/// One page with a big raw RGB picture (about 2 MB, easy to shrink) and a
/// line of text, optionally rotated or on an offset page box.
Uint8List bigPicturePdf(
    {int rotate = 0,
    String mediaBox = '0 0 595 842',
    int x = 50,
    int y = 500}) {
  final r = math.Random(5);
  const bw = 900, bh = 700;
  final big = Uint8List(bw * bh * 3);
  for (var i = 0; i < big.length; i++) {
    big[i] = (i ~/ 3 % bw * 255 ~/ bw + r.nextInt(40)) % 256;
  }
  final content = latin1.encode('q 300 0 0 233 $x $y cm /Im1 Do Q\n'
      'BT /F1 14 Tf $x ${y - 150} Td (Big picture page) Tj ET\n');
  return rawPdf([
    latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'),
    latin1.encode('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
    latin1.encode(
        '<< /Type /Page /Parent 2 0 R /MediaBox [$mediaBox] /Rotate $rotate '
        '/Resources << /XObject << /Im1 4 0 R >> /Font << /F1 6 0 R >> >> /Contents 5 0 R >>'),
    [
      ...latin1.encode(
          '<< /Type /XObject /Subtype /Image /Width $bw /Height $bh '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Length ${big.length} >>\nstream\n'),
      ...big,
      ...latin1.encode('\nendstream'),
    ],
    [
      ...latin1.encode('<< /Length ${content.length} >>\nstream\n'),
      ...content,
      ...latin1.encode('\nendstream'),
    ],
    latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'),
  ]);
}

/// One page: a big raw RGB image XObject (compressible) and, next to it,
/// a small inline image, plus text. PDFium can't write inline images back
/// when it regenerates a page, so this page must never be touched.
Uint8List inlineImagePdf() {
  final r = math.Random(7);
  const bw = 900, bh = 700;
  final big = Uint8List(bw * bh * 3);
  for (var i = 0; i < big.length; i++) {
    big[i] = (i ~/ 3 % bw * 255 ~/ bw + r.nextInt(40)) % 256;
  }
  // Inline image bytes avoid 'E' / 'I' so "EI" can't appear inside.
  final inline = List<int>.generate(40 * 30 * 3, (i) => 0x90 + (i % 50));
  final content = <int>[
    ...latin1.encode('q 300 0 0 233 50 500 cm /Im1 Do Q\n'
        'q 120 0 0 90 400 520 cm\nBI /W 40 /H 30 /CS /RGB /BPC 8 ID '),
    ...inline,
    ...latin1
        .encode('\nEI Q\nBT /F1 14 Tf 50 300 Td (Inline image page) Tj ET\n'),
  ];
  return rawPdf([
    latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'),
    latin1.encode('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
    latin1.encode('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /XObject << /Im1 4 0 R >> /Font << /F1 6 0 R >> >> /Contents 5 0 R >>'),
    [
      ...latin1.encode(
          '<< /Type /XObject /Subtype /Image /Width $bw /Height $bh '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Length ${big.length} >>\nstream\n'),
      ...big,
      ...latin1.encode('\nendstream'),
    ],
    [
      ...latin1.encode('<< /Length ${content.length} >>\nstream\n'),
      ...content,
      ...latin1.encode('\nendstream'),
    ],
    latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'),
  ]);
}

/// Mean grey level of a fractional region of an image.
double meanGrey(img.Image im, double x0, double y0, double x1, double y1) {
  var s = 0.0, n = 0;
  for (var y = (y0 * im.height).round(); y < (y1 * im.height).round(); y++) {
    for (var x = (x0 * im.width).round(); x < (x1 * im.width).round(); x++) {
      s += img.getLuminance(im.getPixel(x, y));
      n++;
    }
  }
  return s / n;
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  test('a PDF already inside the size window is returned unchanged', () async {
    final src = await textPdf(2);
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 500);
    expect(r, isNotNull);
    expect(r!.bytes, src);
    expect(r.imagesRecompressed, 0);
    expect(r.paddedBytes, 0);
  });

  test('a small PDF is padded validly up to the minimum', () async {
    final src = await textPdf(2);
    final r = await PdfCompressor.compress(src, minKb: 50, maxKb: 200);
    expect(r, isNotNull);
    expect(r!.bytes.length, inInclusiveRange(50 * 1024, 200 * 1024));
    expect(r.paddedBytes, greaterThan(0));
    expect(await texts(r.bytes), await texts(src));
    expect(await PdfTools.pageCount(r.bytes), 2);
    // The padding is a proper incremental update pointing back with /Prev.
    final tail = latin1.decode(r.bytes.sublist(r.bytes.length - 400),
        allowInvalid: true);
    expect(tail, contains('/Prev'));
    expect(tail.trimRight(), endsWith('%%EOF'));
  });

  test('pictures shrink under the limit; text, pages and links stay', () async {
    final src = await photoPdf();
    expect(src.length, greaterThan(5 * 1024 * 1024));
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 400);
    expect(r, isNotNull);
    expect(r!.bytes.length, lessThanOrEqualTo(400 * 1024));
    expect(r.imagesRecompressed, 2);
    expect(r.jpegQuality, isNotNull);
    expect(await texts(r.bytes), await texts(src));
    final d = await openMem(r.bytes);
    try {
      expect(d.pages, hasLength(2));
      expect(await d.pages.first.loadLinks(enableAutoLinkDetection: false),
          isNotEmpty);
    } finally {
      await d.dispose();
    }
    // The photo is still there (not blank) on the page.
    final page = await render(r.bytes, 0, dpi: 72);
    expect(meanGrey(page, 0.15, 0.12, 0.6, 0.45), lessThan(230));
  });

  test('a transparent picture keeps its see-through areas', () async {
    final logo = img.Image(width: 600, height: 600, numChannels: 4);
    img.fill(logo, color: img.ColorRgba8(0, 0, 0, 0));
    img.fillCircle(logo,
        x: 300, y: 300, radius: 120, color: img.ColorRgba8(200, 30, 30, 255));
    final d = pw.Document()
      ..addPage(pw.Page(
          build: (_) => pw.Column(children: [
                pw.Text('Logo page'),
                pw.Image(
                    pw.MemoryImage(Uint8List.fromList(img.encodePng(logo))),
                    width: 300,
                    height: 300),
                pw.Image(
                    pw.MemoryImage(Uint8List.fromList(
                        img.encodePng(photo(1600, 1200, 9)))),
                    width: 300,
                    height: 225),
              ])));
    final src = await d.save();
    final r = await PdfCompressor.compress(src,
        minKb: 1, maxKb: (src.length ~/ 1024) ~/ 3);
    expect(r, isNotNull);
    final before = await render(src, 0, dpi: 72),
        after = await render(r!.bytes, 0, dpi: 72);
    // Corner of the logo box: white (transparent) in both, never black.
    final x = (before.width * 0.5).round(), y = (before.height * 0.16).round();
    final b = img.getLuminance(before.getPixel(x, y)),
        a = img.getLuminance(after.getPixel(x, y));
    expect(b, greaterThan(240));
    expect(a, greaterThan(240));
  });

  test('a small shared logo plus photos: no growth, text kept', () async {
    final shared =
        pw.MemoryImage(Uint8List.fromList(img.encodePng(photo(500, 200, 3))));
    final d = pw.Document();
    for (var i = 0; i < 4; i++) {
      d.addPage(pw.Page(
          build: (_) => pw.Column(children: [
                pw.Image(shared, width: 120, height: 48),
                pw.Text('Page ${i + 1}'),
                pw.Image(
                    pw.MemoryImage(Uint8List.fromList(
                        img.encodePng(photo(1200, 900, 20 + i)))),
                    width: 300,
                    height: 225),
              ])));
    }
    final src = await d.save();
    final r = await PdfCompressor.compress(src,
        minKb: 1, maxKb: (src.length ~/ 1024) ~/ 4);
    expect(r, isNotNull);
    expect(r!.bytes.length, lessThan(src.length ~/ 4 + 1024));
    // The 4 photos, plus the logo (stored once) only if that saved space.
    expect(r.imagesRecompressed, anyOf(4, 5));
    expect(await texts(r.bytes), await texts(src));
  });

  test('one big photo shared by every page is shrunk on all pages', () async {
    // A 1600x1200 photo stored once and drawn on 3 pages (as reportlab and
    // many generators do): it must not block shrinking.
    final r0 = math.Random(11);
    const bw = 1200, bh = 900;
    final big = Uint8List(bw * bh * 3);
    for (var i = 0; i < big.length; i++) {
      big[i] = (i ~/ 3 % bw * 255 ~/ bw + r0.nextInt(60)) % 256;
    }
    List<int> page(int n) => latin1.encode(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /XObject << /Im1 6 0 R >> /Font << /F1 7 0 R >> >> /Contents ${n + 7} 0 R >>');
    List<int> content(int n) {
      final c = latin1.encode('q 300 0 0 225 60 500 cm /Im1 Do Q\n'
          'BT /F1 14 Tf 60 400 Td (Shared photo page $n) Tj ET\n');
      return [
        ...latin1.encode('<< /Length ${c.length} >>\nstream\n'),
        ...c,
        ...latin1.encode('\nendstream')
      ];
    }

    final src = rawPdf([
      latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'),
      latin1.encode('<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 >>'),
      page(1),
      page(2),
      page(3),
      [
        ...latin1.encode(
            '<< /Type /XObject /Subtype /Image /Width $bw /Height $bh '
            '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Length ${big.length} >>\nstream\n'),
        ...big,
        ...latin1.encode('\nendstream'),
      ],
      latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'),
      content(1),
      content(2),
      content(3),
    ]);
    expect(src.length, greaterThan(3 * 1024 * 1024));
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 400);
    expect(r, isNotNull);
    expect(r!.imagesRecompressed, 1, reason: 'one stored picture, 3 uses');
    expect(r.bytes.length, lessThanOrEqualTo(400 * 1024));
    expect(await texts(r.bytes),
        ['Shared photo page 1', 'Shared photo page 2', 'Shared photo page 3']);
    for (final i in [0, 1, 2]) {
      final after = await render(r.bytes, i);
      expect(
          meanGrey(
              after, 60 / 595, (842 - 725) / 842, 360 / 595, (842 - 500) / 842),
          lessThan(220)); // the photo is still on every page
    }
  });

  test('a shared picture is left alone when copies would not save space',
      () async {
    // Tiny, already well-compressed picture on 30 pages: 30 JPEG copies
    // would be bigger than the one stored original.
    final jpg =
        Uint8List.fromList(img.encodeJpg(photo(300, 200, 4), quality: 30));
    final d = pw.Document();
    for (var i = 0; i < 30; i++) {
      d.addPage(pw.Page(
          build: (_) => pw.Column(children: [
                pw.Image(pw.MemoryImage(jpg), width: 300, height: 200),
                pw.Text('Repeat page ${i + 1}'),
              ])));
    }
    final src = await d.save();
    // Just over the limit: any result must be smaller than the input and
    // keep the text (replacing the shared picture would only add bytes).
    final r = await PdfCompressor.compress(src,
        minKb: 1, maxKb: (src.length ~/ 1024) - 1);
    if (r != null) {
      expect(r.bytes.length, lessThan(src.length));
      expect(await texts(r.bytes), await texts(src));
    }
  });

  test(
      'a page with an inline image: the big picture shrinks, the inline one stays',
      () async {
    final src = inlineImagePdf();
    final before = await render(src, 0, dpi: 72);
    // Inline image area (x 400..520, y 520..610 pt) is dark-ish purple.
    final inlineArea = meanGrey(
        before, 400 / 595, (842 - 610) / 842, 520 / 595, (842 - 520) / 842);
    expect(inlineArea, lessThan(200));
    // Pictures are replaced as stored objects; the page content (with the
    // inline image in it) is never rewritten.
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 200);
    expect(r, isNotNull);
    expect(r!.bytes.length, lessThanOrEqualTo(200 * 1024));
    expect(r.imagesRecompressed, 1);
    final after = await render(r.bytes, 0, dpi: 72);
    expect(
        meanGrey(
            after, 400 / 595, (842 - 610) / 842, 520 / 595, (842 - 520) / 842),
        closeTo(inlineArea, 3));
    expect(await texts(r.bytes), await texts(src));
  });

  test('a picture inside a form object shrinks and stays in place', () async {
    // Page -> form XObject -> image, as many generators (and scanners) write.
    final r0 = math.Random(5);
    const bw = 1400, bh = 1000;
    final big = Uint8List(bw * bh * 3);
    for (var i = 0; i < big.length; i++) {
      big[i] = (i ~/ 3 % bw * 255 ~/ bw + r0.nextInt(50)) % 256;
    }
    final content = latin1.encode('q 400 0 0 286 90 450 cm /Fm1 Do Q\n'
        'BT /F1 14 Tf 90 400 Td (Form picture page) Tj ET\n');
    final form = latin1.encode('q 1 0 0 1 0 0 cm /Im1 Do Q\n');
    final src = rawPdf([
      latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'),
      latin1.encode('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
      latin1.encode('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
          '/Resources << /XObject << /Fm1 4 0 R >> /Font << /F1 6 0 R >> >> /Contents 7 0 R >>'),
      [
        ...latin1.encode('<< /Type /XObject /Subtype /Form /BBox [0 0 1 1] '
            '/Resources << /XObject << /Im1 5 0 R >> >> /Length ${form.length} >>\nstream\n'),
        ...form,
        ...latin1.encode('\nendstream'),
      ],
      [
        ...latin1.encode(
            '<< /Type /XObject /Subtype /Image /Width $bw /Height $bh '
            '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Length ${big.length} >>\nstream\n'),
        ...big,
        ...latin1.encode('\nendstream'),
      ],
      latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'),
      [
        ...latin1.encode('<< /Length ${content.length} >>\nstream\n'),
        ...content,
        ...latin1.encode('\nendstream'),
      ],
    ]);
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 300);
    expect(r, isNotNull);
    expect(r!.imagesRecompressed, 1);
    expect(r.bytes.length, lessThanOrEqualTo(300 * 1024));
    expect(await texts(r.bytes), ['Form picture page']);
    final before = await render(src, 0), after = await render(r.bytes, 0);
    final area = [90 / 595, (842 - 736) / 842, 490 / 595, (842 - 450) / 842];
    expect(meanGrey(after, area[0], area[1], area[2], area[3]),
        closeTo(meanGrey(before, area[0], area[1], area[2], area[3]), 6));
  });

  for (final rotate in [90, 180, 270]) {
    test('a page rotated $rotate°: picture shrinks and stays in place',
        () async {
      final src = bigPicturePdf(rotate: rotate);
      final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 200);
      expect(r, isNotNull);
      expect(r!.imagesRecompressed, 1);
      final before = await render(src, 0), after = await render(r.bytes, 0);
      expect(after.width, before.width);
      expect(meanGrey(after, 0, 0, 1, 1),
          closeTo(meanGrey(before, 0, 0, 1, 1), 6));
      expect(await texts(r.bytes), ['Big picture page']);
    });
  }

  test('a page box that does not start at 0,0 is handled', () async {
    final src = bigPicturePdf(mediaBox: '100 100 695 942', x: 150, y: 600);
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 200);
    expect(r, isNotNull);
    expect(r!.imagesRecompressed, 1);
    final before = await render(src, 0), after = await render(r.bytes, 0);
    expect(
        meanGrey(after, 0, 0, 1, 1), closeTo(meanGrey(before, 0, 0, 1, 1), 6));
    expect(await texts(r.bytes), ['Big picture page']);
  });

  test('pictures beyond the memory budget: lower resolution, or give up',
      () async {
    final src = await photoPdf();
    final keep = PdfCompressor.pixelBudget;
    try {
      // Room for ~0.3 MP: forces a much lower first resolution.
      PdfCompressor.pixelBudget = 300 * 1000;
      final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 400);
      expect(r, isNotNull);
      expect(r!.imageDpi, lessThan(100));
      expect(await texts(r.bytes), await texts(src));
      // No room at all: returns null instead of risking memory.
      PdfCompressor.pixelBudget = 1000;
      expect(await PdfCompressor.compress(src, minKb: 1, maxKb: 400), isNull);
    } finally {
      PdfCompressor.pixelBudget = keep;
    }
  });

  test('an impossible target returns null (caller rebuilds pages)', () async {
    final src = await textPdf(30);
    expect(await PdfCompressor.compress(src, minKb: 1, maxKb: 1), isNull);
  });

  group('clear messages', () {
    Future<void> expectMsg(Uint8List b, String part) async {
      try {
        await PdfCompressor.compress(b, minKb: 1, maxKb: 1);
        fail('expected PdfToolException');
      } on PdfToolException catch (e) {
        expect(e.message, contains(part));
      }
    }

    test(
        'not a PDF',
        () => expectMsg(
            Uint8List.fromList(img.encodeJpg(photo(40, 40, 1))), 'not a PDF'));
    test('empty', () => expectMsg(Uint8List(0), 'not a PDF'));
    test('damaged', () async {
      final good = await photoPdf(pages: 1);
      await expectMsg(
          Uint8List.fromList(good.sublist(0, good.length ~/ 3)), 'damaged');
    });
    test(
        'encrypted',
        () => expectMsg(
            File('test/fixtures/locked_secret.pdf').readAsBytesSync(),
            'Unlock PDF'));
  });

  test('padPdf leaves files without a classic trailer alone', () {
    expect(
        PdfCompressor.padPdf(
            Uint8List.fromList(latin1.encode('%PDF-1.5\nno trailer here')),
            5000),
        isNull);
  });

  test('pdf package sanity',
      () => expect(pdfw.PdfPageFormat.a4.width, greaterThan(0)));
}
