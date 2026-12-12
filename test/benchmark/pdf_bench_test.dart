@Tags(['benchmark'])
@Timeout(Duration(minutes: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/page_ranges.dart';
import 'package:document_shrinking/core/pdf/pdf_compressor.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import 'bench_util.dart';

/// Renders every page as PNG at exactly [dpi] through PDFium, as the app's
/// PdfRasterizer (printing → platform PDFium/PdfRenderer) does on Android.
/// Opens [pdf] fully in memory. pdfrx's openData streams files over 1 MB
/// through a cross-isolate callback that can stall on the desktop build, so
/// the harness never uses it for big inputs.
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

Future<int> pageCountMem(Uint8List pdf) async {
  final d = await openMem(pdf);
  try {
    return d.pages.length;
  } finally {
    await d.dispose();
  }
}

/// Renders every page as PNG at exactly [dpi] through PDFium, as the app's
/// PdfRasterizer (printing -> platform PDFium/PdfRenderer) does on Android.
Future<List<Uint8List>> rasterPng(Uint8List pdf, int dpi,
    {int limit = 20}) async {
  final d = await openMem(pdf);
  try {
    final out = <Uint8List>[];
    for (var i = 0; i < math.min(limit, d.pages.length); i++) {
      final p = d.pages[i];
      final w = math.max(1, (p.width * dpi / 72).round());
      final h = math.max(1, (p.height * dpi / 72).round());
      final r = (await p.render(
          width: w,
          height: h,
          fullWidth: w.toDouble(),
          fullHeight: h.toDouble(),
          backgroundColor: 0xFFFFFFFF))!;
      try {
        final im = img.Image.fromBytes(
                width: r.width,
                height: r.height,
                bytes: Uint8List.fromList(r.pixels).buffer,
                numChannels: 4,
                order: img.ChannelOrder.bgra)
            .convert(numChannels: 3);
        out.add(Uint8List.fromList(img.encodePng(im)));
      } finally {
        r.dispose();
      }
    }
    return out;
  } finally {
    await d.dispose();
  }
}

Uint8List solidPng(int w, int h, int r, int g, int b, [int a = 255]) {
  final im = img.Image(width: w, height: h, numChannels: 4);
  img.fill(im, color: img.ColorRgba8(r, g, b, a));
  return Uint8List.fromList(img.encodePng(im));
}

/// Stand-in for StampRenderer.watermark (which needs dart:ui): grey diagonal
/// text at 18 % opacity on a transparent page-sized PNG.
Uint8List watermarkPng(double aspect) {
  const w = 1200;
  final h = (w / aspect).round();
  final im = img.Image(width: w, height: h, numChannels: 4);
  img.fill(im, color: img.ColorRgba8(0, 0, 0, 0));
  for (var k = 0; k < 6; k++) {
    img.drawString(im, 'BENCHMARK COPY',
        font: img.arial48,
        x: 150 + k * 90,
        y: 200 + k * 220,
        color: img.ColorRgba8(90, 90, 90, 46));
  }
  return Uint8List.fromList(img.encodePng(im));
}

Uint8List pageNumberPng(int n, int total) {
  final im = img.Image(width: 160, height: 60, numChannels: 4);
  img.fill(im, color: img.ColorRgba8(0, 0, 0, 0));
  img.drawString(im, '$n / $total',
      font: img.arial48, x: 5, y: 5, color: img.ColorRgba8(0, 0, 0, 255));
  return Uint8List.fromList(img.encodePng(im));
}

void main() {
  if (skipUnlessEnabled()) return;
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  test('01 compress PDF (as the Studio PDF slot does it)', () async {
    // Studio logic: a PDF already inside the window is kept; otherwise
    // PdfCompressor (keeps text, shrinks pictures); if that returns null,
    // pages are rebuilt as images (PdfRasterizer + PdfShrinker). On the host
    // PDFium renders the pages in place of the printing plugin.
    final csv = Csv('compress', 'compress', [
      'input',
      'pages',
      'min_kb',
      'target_kb',
      'method',
      'out_bytes',
      'hit_target',
      'jpeg_quality',
      'image_dpi',
      'padded',
      'warnings',
      'total_ms',
      'file'
    ]);
    final cases = <(String, int, int)>[
      for (final i in ['vec_5_a4', 'vec_20_a4', 'scan_5', 'scan_20', 'mixed'])
        for (final t in [100, 300, 1024]) (i, 1, t),
      ('vec_5_a4', 50, 300), // QuickTool default minimum
      ('vec_20_a4', 50, 300),
      ('mixed', 1, 4096),
    ];
    for (final (input, minKb, target) in cases) {
      final src = corpus('pdf/$input.pdf');
      final name = '${input}_min${minKb}_${target}kb.pdf';
      final sw = Stopwatch()..start();
      try {
        String method;
        Uint8List out;
        int? q, dpi;
        var padded = 0;
        var warnings = <String>[];
        final kb = src.length / 1024;
        if (kb >= minKb && kb <= target) {
          method = 'kept_original';
          out = src;
        } else {
          final r =
              await PdfCompressor.compress(src, minKb: minKb, maxKb: target)
                  .timeout(const Duration(minutes: 5));
          if (r != null) {
            method = 'kept_text';
            out = r.bytes;
            q = r.jpegQuality;
            dpi = r.imageDpi;
            padded = r.paddedBytes;
            warnings = r.warnings;
          } else {
            method = 'rebuilt_as_images';
            final pages =
                await rasterPng(src, 150).timeout(const Duration(minutes: 3));
            final s = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
                pageImagesBytes: pages,
                minKb: minKb,
                maxKb: target,
                targetDpi: 150));
            out = s.pdfBytes;
            q = s.appliedJpegQuality;
            padded = s.paddedBytesCount;
            warnings = s.qualityWarnings;
          }
        }
        writeOut('compress', name, out);
        csv.add({
          'input': input,
          'pages': await pageCountMem(out),
          'min_kb': minKb,
          'target_kb': target,
          'method': method,
          'out_bytes': out.length,
          'hit_target':
              out.length <= target * 1024 && out.length >= minKb * 1024,
          'jpeg_quality': q,
          'image_dpi': dpi,
          'padded': padded,
          'warnings': warnings.join(' | '),
          'total_ms': sw.elapsedMilliseconds,
          'file': name,
        });
      } catch (e) {
        csv.add({
          'input': input,
          'min_kb': minKb,
          'target_kb': target,
          'warnings': 'ERROR $e'
        });
      }
    }
    csv.save();
  });

  test('02 merge / split / organise', () async {
    final csv = Csv('merge_split', 'merge_split', [
      'case',
      'op',
      'inputs',
      'out_pages',
      'out_bytes',
      'median_ms',
      'file'
    ]);
    Future<void> rec(
        String c, String op, String inputs, Uint8List out, int ms) async {
      final name = '$c.pdf';
      writeOut('merge_split', name, out);
      csv.add({
        'case': c,
        'op': op,
        'inputs': inputs,
        'out_pages': await PdfTools.pageCount(out),
        'out_bytes': out.length,
        'median_ms': ms,
        'file': name,
      });
    }

    final two = ['vec_5_a4', 'vec_5_letter'];
    var (out, ms) = await timed(
        () => PdfTools.merge([for (final f in two) corpus('pdf/$f.pdf')]));
    await rec('merge_2', 'merge', two.join('+'), out, ms);

    final ten = [
      'vec_1_a4',
      'vec_5_letter',
      'vec_20_a4',
      'rich_features',
      'fonts_embedded',
      'pdfa_1b',
      'scan_5',
      'vec_1_letter',
      'vec_5_a4',
      'vec_20_letter'
    ];
    (out, ms) = await timed(
        () => PdfTools.merge([for (final f in ten) corpus('pdf/$f.pdf')]));
    await rec('merge_10', 'merge', ten.join('+'), out, ms);

    final four = List.filled(4, 'vec_5_a4');
    (out, ms) = await timed(
        () => PdfTools.merge([for (final f in four) corpus('pdf/$f.pdf')]));
    await rec('merge_20pages', 'merge', four.join('+'), out, ms);

    (out, ms) = await timed(() => PdfTools.merge(
        [corpus('pdf/rich_features.pdf'), corpus('pdf/vec_1_a4.pdf')]));
    await rec('merge_rich', 'merge', 'rich_features+vec_1_a4', out, ms);

    final hundred = corpus('pdf/vec_100_a4.pdf');
    final groups = [PageRanges.parse('1-3, 5, 8-', 100)];
    var (parts, sms) = await timed(() => PdfTools.split(hundred, groups));
    await rec(
        'split_1-3_5_8-', 'split', 'vec_100_a4 "1-3, 5, 8-"', parts.first, sms);

    (parts, sms) =
        await timed(() => PdfTools.split(hundred, PageRanges.chunks(100, 1)));
    csv.add({
      'case': 'split_every_page',
      'op': 'split',
      'inputs': 'vec_100_a4 x100',
      'out_pages': parts.length,
      'out_bytes': parts.fold<int>(0, (s, p) => s + p.length),
      'median_ms': sms
    });
    writeOut('merge_split', 'split_every_page_p37.pdf', parts[36]);

    (out, ms) = await timed(() => PdfTools.organize(
        corpus('pdf/rich_features.pdf'),
        const [PageEdit(2, 1), PageEdit(0), PageEdit(1, 2)]));
    await rec(
        'organize_rich', 'organize', 'rich: order 3,1,2 rot 90,0,180', out, ms);

    (out, ms) =
        await timed(() => PdfTools.organize(corpus('pdf/vec_20_a4.pdf'), [
              for (var i = 19; i >= 0; i--)
                if (i % 4 != 0) PageEdit(i, i % 4)
            ]));
    await rec('organize_vec20', 'organize',
        'vec_20: reverse, drop 1,5,9,13,17, rot i%4', out, ms);

    (out, ms) = await timed(() => PdfTools.organize(
        corpus('pdf/pdfa_1b.pdf'), const [PageEdit(1), PageEdit(0)]));
    await rec('organize_pdfa', 'organize', 'pdfa_1b swap 1,2', out, ms);
    csv.save();
  });

  test('03 PDF to images (renderPages)', () async {
    final csv = Csv('render', 'render', [
      'input',
      'dpi',
      'page_w_pt',
      'page_h_pt',
      'out_w',
      'out_h',
      'expected_w',
      'expected_h',
      'bytes',
      'median_ms',
      'file'
    ]);
    // Poster page (2000 x 1500 mm) for the 4000 px cap.
    final poster = pw.Document()
      ..addPage(pw.Page(
          pageFormat: const pdfw.PdfPageFormat(
              2000 * pdfw.PdfPageFormat.mm, 1500 * pdfw.PdfPageFormat.mm),
          build: (_) => pw.Center(
              child: pw.Text('POSTER',
                  style: const pw.TextStyle(fontSize: 400)))));
    final posterBytes = await poster.save();
    writeOut('render', 'poster_input.pdf', posterBytes);
    final inputs = <String, Uint8List>{
      'vec_1_a4': corpus('pdf/vec_1_a4.pdf'),
      'vec_1_letter': corpus('pdf/vec_1_letter.pdf'),
      'fonts_embedded': corpus('pdf/fonts_embedded.pdf'),
      'poster': posterBytes,
    };
    for (final e in inputs.entries) {
      final size = (await PdfTools.pageSizes(e.value)).first;
      for (final dpi in [100, 150, 300]) {
        final (jpgs, ms) = await timed(
            () => PdfTools.renderPages(e.value, dpi: dpi, pages: [0]));
        final d = img.decodeJpg(jpgs.first)!;
        final name = '${e.key}_${dpi}dpi.jpg';
        writeOut('render', name, jpgs.first);
        csv.add({
          'input': e.key,
          'dpi': dpi,
          'page_w_pt': size.width,
          'page_h_pt': size.height,
          'out_w': d.width,
          'out_h': d.height,
          'expected_w': (size.width * dpi / 72).round(),
          'expected_h': (size.height * dpi / 72).round(),
          'bytes': jpgs.first.length,
          'median_ms': ms,
          'file': name,
        });
      }
    }
    csv.save();
  });

  test('04 images to PDF', () async {
    final csv = Csv('images_to_pdf', 'images_to_pdf',
        ['input', 'size', 'out_bytes', 'median_ms', 'result', 'file']);
    final inputs = [
      'photo_12mp_exif6_gps.jpg',
      'transparent.png',
      'chart_cmyk.jpg',
      'png16.png',
      'progressive.jpg',
      'photo.webp',
      'photo.gif',
      'chart_srgb.png'
    ];
    for (final f in inputs) {
      for (final size in PdfPageSize.values) {
        final name = '${f.replaceAll('.', '_')}_${size.name}.pdf';
        try {
          final (out, ms) = await timed(
              () => PdfTools.imagesToPdf([corpus('image/$f')], size: size),
              runs: f.startsWith('photo_12mp') ? 3 : 1);
          writeOut('images_to_pdf', name, out);
          csv.add({
            'input': f,
            'size': size.name,
            'out_bytes': out.length,
            'median_ms': ms,
            'result': 'ok',
            'file': name
          });
        } catch (e) {
          csv.add({'input': f, 'size': size.name, 'result': 'ERROR $e'});
        }
      }
    }
    // Scanner path: three straightened page photos (from the straighten
    // benchmark inputs) into one A4 PDF.
    final pages = [
      for (var i = 1; i <= 3; i++) corpus('photo_doc/docphoto_$i.jpg')
    ];
    final (out, ms) = await timed(() => PdfTools.imagesToPdf(pages), runs: 1);
    writeOut('images_to_pdf', 'multi_3_a4.pdf', out);
    csv.add({
      'input': 'docphoto_1..3',
      'size': 'a4',
      'out_bytes': out.length,
      'median_ms': ms,
      'result': 'ok',
      'file': 'multi_3_a4.pdf'
    });
    csv.save();
  });

  test('05 fill & sign / 07 redact / 08 watermark (overlay; redact flattens)',
      () async {
    final csv = Csv('stamp', 'stamp', [
      'case',
      'input',
      'stamped_pages',
      'in_bytes',
      'out_bytes',
      'median_ms',
      'left',
      'top',
      'width',
      'height',
      'file'
    ]);
    // 05 Fill & sign: pure red box on page 2 so it can be located exactly.
    final vec5 = corpus('pdf/vec_5_a4.pdf');
    const s = (l: 0.55, t: 0.80, w: 0.30, h: 0.08);
    // As FillSignScreen does it: stamps laid on top, pages kept.
    var (out, ms) =
        await timed(() async => (await PdfTools.overlayStamps(vec5, [
              PageStamp(
                  pageIndex: 1,
                  png: solidPng(300, 80, 255, 0, 0),
                  left: s.l,
                  top: s.t,
                  width: s.w,
                  height: s.h)
            ]))
                .bytes);
    writeOut('stamp', 'sign_vec5_p2.pdf', out);
    csv.add({
      'case': 'fill_sign',
      'input': 'vec_5_a4',
      'stamped_pages': '2',
      'in_bytes': vec5.length,
      'out_bytes': out.length,
      'median_ms': ms,
      'left': s.l,
      'top': s.t,
      'width': s.w,
      'height': s.h,
      'file': 'sign_vec5_p2.pdf'
    });

    // 07 Redact: box over "Rich page 1 CONFIDENTIAL-1000" (drawn at y=760pt
    // on A4, 14pt). Page 2 keeps CONFIDENTIAL-1001 unredacted.
    final rich = corpus('pdf/rich_features.pdf');
    const r = (l: 0.10, t: 0.07, w: 0.60, h: 0.035);
    (out, ms) = await timed(() => PdfTools.stampPages(rich, [
          PageStamp(
              pageIndex: 0,
              png: solidPng(8, 8, 0, 0, 0),
              left: r.l,
              top: r.t,
              width: r.w,
              height: r.h)
        ]));
    writeOut('stamp', 'redact_rich_p1.pdf', out);
    csv.add({
      'case': 'redact',
      'input': 'rich_features',
      'stamped_pages': '1',
      'in_bytes': rich.length,
      'out_bytes': out.length,
      'median_ms': ms,
      'left': r.l,
      'top': r.t,
      'width': r.w,
      'height': r.h,
      'file': 'redact_rich_p1.pdf'
    });

    // Redact on a scanned page (image-only content).
    final scan5 = corpus('pdf/scan_5.pdf');
    (out, ms) = await timed(
        () => PdfTools.stampPages(scan5, [
              PageStamp(
                  pageIndex: 0,
                  png: solidPng(8, 8, 0, 0, 0),
                  left: 0.10,
                  top: 0.07,
                  width: 0.8,
                  height: 0.05)
            ]),
        runs: 1);
    writeOut('stamp', 'redact_scan5_p1.pdf', out);
    csv.add({
      'case': 'redact_scan',
      'input': 'scan_5',
      'stamped_pages': '1',
      'in_bytes': scan5.length,
      'out_bytes': out.length,
      'median_ms': ms,
      'left': 0.10,
      'top': 0.07,
      'width': 0.8,
      'height': 0.05,
      'file': 'redact_scan5_p1.pdf'
    });

    // 08 Watermark + page numbers on every page (as WatermarkPdfScreen).
    final sizes = await PdfTools.pageSizes(vec5);
    final stamps = <PageStamp>[];
    for (var i = 0; i < sizes.length; i++) {
      final aspect = sizes[i].width / sizes[i].height;
      stamps.add(PageStamp(
          pageIndex: i,
          png: watermarkPng(aspect),
          left: 0,
          top: 0,
          width: 1,
          height: 1));
      const width = 0.16;
      final height = width * aspect / (160 / 60);
      stamps.add(PageStamp(
          pageIndex: i,
          png: pageNumberPng(i + 1, sizes.length),
          left: (1 - width) / 2,
          top: 1 - height - 0.025,
          width: width,
          height: height));
    }
    // Non-Latin watermark text: the picture is laid on top of each page.
    (out, ms) = await timed(
        () async => (await PdfTools.overlayStamps(vec5, stamps)).bytes);
    writeOut('stamp', 'watermark_image_vec5.pdf', out);
    csv.add({
      'case': 'watermark_image_fallback',
      'input': 'vec_5_a4',
      'stamped_pages': 'all',
      'in_bytes': vec5.length,
      'out_bytes': out.length,
      'median_ms': ms,
      'file': 'watermark_image_vec5.pdf'
    });
    // Default path for Latin text (what WatermarkPdfScreen uses): vector text.
    (out, ms) = await timed(() => PdfTools.watermarkPages(vec5,
        watermark: 'BENCHMARK COPY', pageNumbers: true));
    writeOut('stamp', 'watermark_vec5.pdf', out);
    csv.add({
      'case': 'watermark',
      'input': 'vec_5_a4',
      'stamped_pages': 'all',
      'in_bytes': vec5.length,
      'out_bytes': out.length,
      'median_ms': ms,
      'file': 'watermark_vec5.pdf'
    });
    // rich_features.pdf: bookmarks, links, forms and metadata must survive.
    out = await PdfTools.watermarkPages(rich,
        watermark: 'BENCHMARK COPY', pageNumbers: true);
    writeOut('stamp', 'watermark_rich.pdf', out);
    csv.add({
      'case': 'watermark_rich',
      'input': 'rich_features',
      'stamped_pages': 'all',
      'in_bytes': rich.length,
      'out_bytes': out.length,
      'file': 'watermark_rich.pdf'
    });
    writeOut('stamp', 'watermark_stamp.png',
        watermarkPng(sizes.first.width / sizes.first.height));
    csv.save();
  });

  test('09 unlock', () async {
    final csv = Csv('unlock', 'unlock', [
      'input',
      'password',
      'needs_password',
      'outcome',
      'message',
      'out_bytes',
      'ms',
      'file'
    ]);
    for (final f in [
      'enc_rc4_40',
      'enc_rc4_128',
      'enc_aes_128',
      'enc_aes_256',
      'enc_owner_only'
    ]) {
      final bytes = corpus('pdf/enc/$f.pdf');
      bool? needs;
      try {
        needs = await PdfTools.needsPassword(bytes);
      } catch (_) {}
      for (final pwd in ['user123', 'wrong-pass', '']) {
        final res = await robust('unlock', f, () => PdfTools.unlock(bytes, pwd),
            limit: const Duration(seconds: 10));
        String? file;
        if (res['outcome'] == 'returned') {
          // robust() only returns the length; rerun once to keep the file.
          final out = await PdfTools.unlock(bytes, pwd);
          file = '${f}_${pwd.isEmpty ? 'empty' : pwd}.pdf';
          writeOut('unlock', file, out);
        }
        csv.add({
          'input': f,
          'password': pwd,
          'needs_password': needs,
          'outcome': res['outcome'],
          'message': res['detail'],
          'ms': res['ms'],
          'file': file,
          'out_bytes': file == null
              ? null
              : File('${outDir('unlock').path}/$file').lengthSync()
        });
      }
    }
    csv.save();
  });

  test('06 searchable PDF builder (Tesseract lines as OCR input)', () async {
    final linesFile =
        File('$repoRoot/build/benchmark/ocr/tesseract_lines_scan_5.json');
    if (!linesFile.existsSync()) {
      markTestSkipped(
          'run python -P tool/benchmark/run_reference.py pre first');
      return;
    }
    final data = (jsonDecode(linesFile.readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final pages = <OcrPage>[
      for (final p in data)
        OcrPage(corpus(p['image'] as String), [
          for (final l in (p['lines'] as List).cast<Map<String, dynamic>>())
            OcrLine(
                l['text'] as String,
                (l['left'] as num).toDouble(),
                (l['top'] as num).toDouble(),
                (l['width'] as num).toDouble(),
                (l['height'] as num).toDouble())
        ])
    ];
    final (out, ms) = await timed(() => SearchablePdf.build(pages), runs: 1);
    writeOut('ocr', 'searchable_scan_5.pdf', out);
    // Non-Latin handling.
    final sample = SearchablePdf.latin1Safe('Café €5 “quoted” 中文 Ελληνικά');
    File('${outDir('ocr').path}/latin1safe.txt').writeAsStringSync(sample);
    final csv = Csv('ocr', 'searchable_build',
        ['pages', 'out_bytes', 'ms', 'latin1safe_sample']);
    csv.add({
      'pages': pages.length,
      'out_bytes': out.length,
      'ms': ms,
      'latin1safe_sample': sample
    });
    csv.save();
  });

  test('15 robustness: PDF tools on damaged files', () async {
    final csv = Csv('robustness', 'robustness_pdf',
        ['tool', 'input', 'outcome', 'type', 'detail', 'ms']);
    final bad = {
      for (final f in [
        'truncated',
        'broken_xref',
        'zero_pages',
        'jpeg_renamed'
      ])
        f: corpus('pdf/damaged/$f.pdf'),
      'empty_file': Uint8List(0),
    };
    for (final e in bad.entries) {
      final b = e.value, n = e.key;
      final good = corpus('pdf/vec_1_a4.pdf');
      csv.add(await robust('pageCount', n, () => PdfTools.pageCount(b)));
      csv.add(await robust('merge', n, () => PdfTools.merge([b, good])));
      csv.add(await robust(
          'split',
          n,
          () => PdfTools.split(b, [
                [0]
              ])));
      csv.add(await robust(
          'organize', n, () => PdfTools.organize(b, const [PageEdit(0)])));
      csv.add(await robust('renderPages', n, () => PdfTools.renderPages(b)));
      csv.add(await robust(
          'stampPages',
          n,
          () => PdfTools.stampPages(b, [
                PageStamp(
                    pageIndex: 0,
                    png: solidPng(8, 8, 0, 0, 0),
                    left: 0,
                    top: 0,
                    width: .1,
                    height: .1)
              ])));
      csv.add(
          await robust('needsPassword', n, () => PdfTools.needsPassword(b)));
      csv.add(await robust('unlock', n, () => PdfTools.unlock(b, 'x')));
      csv.add(await robust('compress(raster+shrink)', n, () async {
        final pages = await rasterPng(b, 150);
        return PdfShrinker.shrinkPagesToPdf(
            PdfShrinkRequest(pageImagesBytes: pages, minKb: 1, maxKb: 300));
      }));
      csv.add(await robust(
          'compress(shrink raw bytes)',
          n,
          () => PdfShrinker.shrinkPagesToPdf(
              PdfShrinkRequest(pageImagesBytes: [b], minKb: 1, maxKb: 300))));
      csv.add(await robust('imagesToPdf', n, () => PdfTools.imagesToPdf([b])));
    }
    // Encrypted input to compress (should be refused clearly).
    final enc = corpus('pdf/enc/enc_aes_256.pdf');
    csv.add(await robust(
        'compress(shrink raw bytes)',
        'enc_aes_256',
        () => PdfShrinker.shrinkPagesToPdf(
            PdfShrinkRequest(pageImagesBytes: [enc], minKb: 1, maxKb: 300))));
    csv.add(await robust('merge', 'enc_aes_256',
        () => PdfTools.merge([enc, corpus('pdf/vec_1_a4.pdf')])));
    csv.add(await robust(
        'split',
        'vec_5_a4 page 9',
        () => PdfTools.split(corpus('pdf/vec_5_a4.pdf'), [
              [8]
            ])));
    csv.save();
  });
}
