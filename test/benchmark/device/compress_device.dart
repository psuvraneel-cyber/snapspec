// On-device check of Compress PDF: PdfCompressor on Android PDFium, the
// Studio screen end to end (text kept / clear message instead of silent page
// loss), and whether pdfrx's large-file opening stalls on Android. Not a
// *_test.dart file: tool/benchmark/run_device_compress.sh copies it to
// integration_test/ for the run.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/pdf/pdf_compressor.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/input_file.dart';
import 'package:document_shrinking/models/portal_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

// ignore: avoid_print
void emit(Map<String, Object?> m) => print('BENCH_RESULT ${jsonEncode(m)}');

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

Future<Uint8List> photoPdf(int pages) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    final png = Uint8List.fromList(img.encodePng(photo(1600, 1200, i)));
    d.addPage(pw.Page(
        build: (_) => pw.Column(children: [
              pw.Text('Report page ${i + 1} with a photo'),
              pw.Image(pw.MemoryImage(png), width: 300, height: 225),
            ])));
  }
  return d.save();
}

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

PortalPreset slot(int minKb, int maxKb) => PortalPreset(
      presetId: 'device_pdf_$maxKb',
      category: 'Test',
      portalName: 'Test',
      slotName: 'PDF',
      docFormat: 'PDF',
      targetWidthPx: 1240,
      targetHeightPx: 1754,
      targetDpi: 150,
      minSizeKb: minKb,
      maxSizeKb: maxKb,
    );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late DocumentRepository repo;

  setUpAll(() async {
    PdfTools.initializer = pdfrxFlutterInitialize;
    await PdfTools.ensureInitialized();
    repo = DocumentRepository();
    repo.seedPresetsFromJsonString(
        await rootBundle.loadString('assets/presets/portal_specs_v1.json'));
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child:
            MaterialApp(theme: buildAppTheme(highContrast: false), home: home),
      );

  testWidgets('PdfCompressor on Android keeps text and meets the target',
      (t) async {
    final src = await photoPdf(3);
    final sw = Stopwatch()..start();
    final r = await PdfCompressor.compress(src, minKb: 1, maxKb: 400);
    final ms = sw.elapsedMilliseconds;
    final same = r != null &&
        (await texts(r.bytes)).join('|') == (await texts(src)).join('|');
    emit({
      'kind': 'compress',
      'in_bytes': src.length,
      'out_bytes': r?.bytes.length,
      'images': r?.imagesRecompressed,
      'q': r?.jpegQuality,
      'dpi': r?.imageDpi,
      'text_same': same,
      'ms': ms
    });
    expect(r, isNotNull);
    expect(r!.bytes.length, lessThanOrEqualTo(400 * 1024));
    expect(same, isTrue);
  });

  testWidgets('Studio: a big PDF is shrunk with its text kept', (t) async {
    final pdf = await photoPdf(2);
    await t.pumpWidget(app(StudioEditorScreen(
        preset: slot(20, 300), initialFiles: [InputFile(pdf, 'marks.pdf')])));
    await t.pumpAndSettle();
    await t.tap(find.text('Fit to portal spec'));
    for (var i = 0; i < 600 && find.text('Result').evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final out = t
        .widget<VerificationReportScreen>(find.byType(VerificationReportScreen))
        .result
        .outputBytes;
    final tx = await texts(out);
    emit({
      'kind': 'studio_kept',
      'out_bytes': out.length,
      'pages': tx.length,
      'passes': find
          .text('Size, format and pages match the portal rules')
          .evaluate()
          .isNotEmpty
    });
    expect(out.length, lessThanOrEqualTo(300 * 1024));
    expect(tx, ['Report page 1 with a photo', 'Report page 2 with a photo']);
  });

  testWidgets(
      'Studio: a 25-page PDF that must be rebuilt says so, no silent page loss',
      (t) async {
    // Vector-only pages can't be shrunk by recompressing pictures, so a
    // tiny limit forces the page-image path, which works up to 20 pages.
    final d = pw.Document();
    for (var i = 0; i < 25; i++) {
      d.addPage(pw.Page(
          build: (_) => pw.Column(children: [
                for (var k = 0; k < 40; k++)
                  pw.Text('Page ${i + 1} line $k ' * 3),
              ])));
    }
    final pdf = await d.save();
    await t.pumpWidget(app(StudioEditorScreen(
        preset: slot(1, (pdf.length ~/ 1024) ~/ 2),
        initialFiles: [InputFile(pdf, 'long.pdf')])));
    await t.pumpAndSettle();
    await t.tap(find.text('Fit to portal spec'));
    final msg = find.textContaining('works for up to 20 pages');
    for (var i = 0;
        i < 600 &&
            msg.evaluate().isEmpty &&
            find.text('Result').evaluate().isEmpty;
        i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    emit({
      'kind': 'studio_25_pages',
      'in_bytes': pdf.length,
      'message_shown': msg.evaluate().isNotEmpty,
      'result_shown': find.text('Result').evaluate().isNotEmpty
    });
    expect(msg, findsOneWidget);
    expect(find.text('Result'), findsNothing);
  });

  testWidgets('pdfrx openData on a large PDF, repeated (stall check)',
      (t) async {
    final big = await photoPdf(3); // several MB: pdfrx streams it via callback
    final times = <int>[];
    String outcome = 'ok';
    for (var i = 0; i < 15; i++) {
      final sw = Stopwatch()..start();
      try {
        final d = await PdfDocument.openData(Uint8List.fromList(big))
            .timeout(const Duration(seconds: 30));
        for (final p in d.pages) {
          await p.loadText().timeout(const Duration(seconds: 30));
        }
        await d.dispose();
        await PdfTools.pageCount(big).timeout(const Duration(seconds: 30));
      } on TimeoutException {
        outcome = 'STALL at iteration $i';
        break;
      }
      times.add(sw.elapsedMilliseconds);
    }
    emit({
      'kind': 'opendata_stall',
      'bytes': big.length,
      'outcome': outcome,
      'ms': times
    });
  });
}
