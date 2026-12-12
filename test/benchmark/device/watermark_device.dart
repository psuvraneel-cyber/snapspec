// On-device check of PdfTools.watermarkPages (PDFium edit API over FFI on
// pdfrx's worker isolate). Not a *_test.dart file: tool/benchmark/
// run_device_watermark.sh copies it to integration_test/ for the run.
//
// Every result is printed as one line: BENCH_RESULT {json}
import 'dart:convert';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

// ignore: avoid_print
void emit(Map<String, Object?> m) => print('BENCH_RESULT ${jsonEncode(m)}');

Future<Uint8List> textPdf(int pages, {bool outline = false}) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(
        build: (_) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (outline) pw.Outline(name: 'c$i', title: 'Chapter ${i + 1}'),
                pw.Text('Body text page ${i + 1}',
                    style: const pw.TextStyle(fontSize: 20)),
              ],
            )));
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

Future<int> outlineCount(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return (await d.loadOutline()).length;
  } finally {
    await d.dispose();
  }
}

Future<img.Image> render(Uint8List pdf, int i) async => img
    .decodeJpg((await PdfTools.renderPages(pdf, dpi: 72, pages: [i])).first)!;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    PdfTools.initializer = pdfrxFlutterInitialize;
    await PdfTools.ensureInitialized();
  });

  testWidgets('watermark + numbers keep text and stay small', (t) async {
    final src = await textPdf(3);
    final sw = Stopwatch()..start();
    final out = await PdfTools.watermarkPages(src,
        watermark: 'CONFIDENTIAL', pageNumbers: true);
    final ms = sw.elapsedMilliseconds;
    final tx = await texts(out);
    final ok = [
      for (var i = 0; i < 3; i++)
        tx[i].contains('Body text page ${i + 1}') &&
            tx[i].contains('CONFIDENTIAL') &&
            tx[i].contains('Page ${i + 1} of 3')
    ];
    emit({
      'kind': 'wm_text',
      'in_bytes': src.length,
      'out_bytes': out.length,
      'ms': ms,
      'pages_ok': ok,
      'page1_text': tx[0]
    });
    expect(ok, everyElement(isTrue));
    expect(out.length, lessThan(src.length * 3 + 20000));
  });

  testWidgets('watermark is faint and visible', (t) async {
    final src = await textPdf(1);
    final im = await render(
        await PdfTools.watermarkPages(src, watermark: 'DRAFT COPY'), 0);
    var grey = 0, black = 0;
    for (var y = (im.height * .35).round();
        y < (im.height * .65).round();
        y++) {
      for (var x = (im.width * .2).round(); x < (im.width * .8).round(); x++) {
        final l = img.getLuminance(im.getPixel(x, y));
        if (l < 250) grey++;
        if (l < 120) black++;
      }
    }
    emit({'kind': 'wm_visible', 'grey_px': grey, 'near_black_px': black});
    expect(grey, greaterThan(200));
    expect(black, 0);
  });

  testWidgets('page numbers bottom centre on rotated pages', (t) async {
    final results = <String, Object?>{};
    for (final turns in [0, 1, 2, 3]) {
      var src = await textPdf(2);
      if (turns > 0) {
        src = await PdfTools.organize(
            src, [PageEdit(0, turns), PageEdit(1, turns)]);
      }
      final before = await render(src, 1);
      final im = await render(
          await PdfTools.watermarkPages(src, pageNumbers: true, ofTotal: false),
          1);
      final band = <int>[];
      var elsewhere = 0;
      for (var y = 0; y < im.height; y++) {
        for (var x = 0; x < im.width; x++) {
          if (img.getLuminance(im.getPixel(x, y)) >= 160) continue;
          if (img.getLuminance(before.getPixel(x, y)) < 160) {
            continue; // body text
          }
          if (y >= im.height * 0.9) {
            band.add(x);
          } else {
            elsewhere++;
          }
        }
      }
      final cx = band.isEmpty
          ? -1.0
          : band.reduce((a, b) => a + b) / band.length / im.width;
      results['rot${turns * 90}'] = {
        'centre_x': cx,
        'band_px': band.length,
        'elsewhere_px': elsewhere
      };
      expect(band, isNotEmpty);
      expect((cx - 0.5).abs(), lessThan(0.03));
      expect(elsewhere, 0);
    }
    emit({'kind': 'wm_rotation', ...results});
  });

  testWidgets('bookmarks survive and pdfrx keeps working afterwards',
      (t) async {
    final src = await textPdf(3, outline: true);
    final before = await outlineCount(src);
    final out = await PdfTools.watermarkPages(src,
        watermark: 'COPY', pageNumbers: true);
    final after = await outlineCount(out);
    // Several jobs in a row on the same worker.
    for (var i = 0; i < 5; i++) {
      await PdfTools.watermarkPages(out, watermark: 'AGAIN $i');
    }
    final pages = await PdfTools.renderPages(out, dpi: 50);
    emit({
      'kind': 'wm_outline',
      'outline_before': before,
      'outline_after': after,
      'render_after_ok': pages.length
    });
    expect(after, before);
    expect(pages, hasLength(3));
  });
}
