import 'dart:convert';
import 'dart:typed_data';

import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/core/utils/slate_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _jpg(img.Image i) => Uint8List.fromList(img.encodeJpg(i));

/// Bounding box (w, h) of dark pixels in [image].
(int, int) _darkBox(img.Image image, {int yFrom = 0, int? yTo}) {
  int minX = 1 << 30, maxX = -1, minY = 1 << 30, maxY = -1;
  for (int y = yFrom; y < (yTo ?? image.height); y++) {
    for (int x = 0; x < image.width; x++) {
      if (image.getPixel(x, y).r < 60) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return (0, 0);
  return (maxX - minX + 1, maxY - minY + 1);
}

void main() {
  group('CRIT-1: aspect ratio is preserved (no stretched faces)', () {
    test('cover mode center-crops a portrait into a landscape box', () async {
      final src = img.Image(width: 1200, height: 1600);
      img.fill(src, color: img.ColorRgb8(200, 200, 200));
      img.fillCircle(src,
          x: 600, y: 650, radius: 150, color: img.ColorRgb8(0, 0, 0));

      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
        sourceBytes: _jpg(src),
        targetWidth: 472,
        targetHeight: 236,
        minKb: 5,
        maxKb: 50,
      ));
      final out = img.decodeJpg(r.outputBytes)!;
      expect(out.width, 472);
      expect(out.height, 236);
      final (w, h) = _darkBox(out);
      expect(w, greaterThan(0));
      expect((w / h - 1).abs(), lessThan(0.08),
          reason: 'circle must stay round, got ${w}x$h');
    });

    test('contain mode keeps the whole signature (no ink cut off)', () async {
      // Wide signature stroke spanning the full source width.
      final src = img.Image(width: 1000, height: 200);
      img.fill(src, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(src,
          x1: 0, y1: 90, x2: 999, y2: 110, color: img.ColorRgb8(0, 0, 0));

      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
        sourceBytes: _jpg(src),
        targetWidth: 240,
        targetHeight: 240,
        minKb: 5,
        maxKb: 50,
        fitMode: FitMode.contain,
      ));
      final out = img.decodeJpg(r.outputBytes)!;
      final (w, _) = _darkBox(out);
      expect(w, greaterThanOrEqualTo(236),
          reason: 'stroke should span the full width, got $w');
    });
  });

  group('CRIT-2: slate sits below the photo', () {
    test('photo content is not painted over by the slate', () async {
      // Dark subject touching the bottom edge of the source ("chin").
      final src = img.Image(width: 413, height: 531);
      img.fill(src, color: img.ColorRgb8(0, 0, 0));

      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
        sourceBytes: _jpg(src),
        targetWidth: 413,
        targetHeight: 531,
        minKb: 20,
        maxKb: 50,
        slateName: 'TEST NAME',
        slateDate: '01-01-2026',
      ));
      final out = img.decodeJpg(r.outputBytes)!;
      final slateTop = 531 - ShrinkEngine.slateHeightFor(531);
      // Just above the slate: still the dark photo.
      expect(out.getPixel(200, slateTop - 3).r, lessThan(60));
      // Inside the slate margin: white.
      expect(out.getPixel(2, 531 - 2).r, greaterThan(200));
      expect(r.sizeKb, inInclusiveRange(20, 50));
    });
  });

  group('CRIT-3: Unicode slate (Hindi / Bengali)', () {
    testWidgets('pre-rendered slate PNG is composited into the output',
        (tester) async {
      await tester.runAsync(() async {
        final slateH = ShrinkEngine.slateHeightFor(531);
        final png = await SlateRenderer.renderPng(
          name: 'राहुल कुमार',
          date: '17-11-2026',
          widthPx: 413,
          heightPx: slateH,
        );
        final slate = img.decodePng(png)!;
        expect(slate.width, 413);
        expect(slate.height, slateH);

        final src = img.Image(width: 413, height: 531);
        img.fill(src, color: img.ColorRgb8(180, 180, 180));
        final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
          sourceBytes: _jpg(src),
          targetWidth: 413,
          targetHeight: 531,
          minKb: 20,
          maxKb: 50,
          slateName: 'राहुल कुमार',
          slateDate: '17-11-2026',
          slateImageBytes: png,
        ));
        final out = img.decodeJpg(r.outputBytes)!;
        final (w, h) = _darkBox(out, yFrom: 531 - slateH + 3);
        expect(w * h, greaterThan(0),
            reason: 'name/date text must be drawn in the slate');
      });
    });
  });

  group('CRIT-4: PDF output respects minKb', () {
    test('clean single page is raised/padded into [minKb, maxKb]', () async {
      final page = img.Image(width: 800, height: 1100);
      img.fill(page, color: img.ColorRgb8(255, 255, 255));

      final r = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
        pageImagesBytes: [_jpg(page)],
        minKb: 50,
        maxKb: 300,
      ));
      expect(r.sizeKb, inInclusiveRange(50, 300));
      final head = latin1.decode(r.pdfBytes.sublist(0, 5));
      final tail = latin1.decode(r.pdfBytes.sublist(r.pdfBytes.length - 8));
      expect(head, '%PDF-');
      expect(tail.trim().endsWith('%%EOF'), isTrue,
          reason: 'no bytes may be appended after %%EOF');
    });

    test('isEncryptedPdf detects /Encrypt and ignores images', () {
      final enc = Uint8List.fromList(
          latin1.encode('%PDF-1.7\n1 0 obj << /Encrypt 2 0 R >> endobj'));
      expect(PdfShrinker.isEncryptedPdf(enc), isTrue);
      final page = img.Image(width: 10, height: 10);
      expect(PdfShrinker.isEncryptedPdf(_jpg(page)), isFalse);
    });
  });
}
