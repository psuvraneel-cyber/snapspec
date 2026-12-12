import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/compliance_checker.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/core/utils/slate_renderer.dart';
import 'package:document_shrinking/features/home_search/home_search_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/input_file.dart';
import 'package:document_shrinking/models/portal_preset.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;

import '../helpers/pump.dart';

void main() {
  late DocumentRepository repo;
  late PortalPreset photo;
  late PortalPreset pdfSlot;

  setUpAll(() {
    repo = DocumentRepository();
    repo.seedPresetsFromJsonString(
        File('assets/presets/portal_specs_v1.json').readAsStringSync());
    photo = repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
    pdfSlot = repo.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_id_pdf');
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: home,
        ),
      );

  Uint8List jpg(int w, int h) =>
      Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)));

  group('HONEST-1: compliance checks measure the real file', () {
    test('engine output passes every photo check', () async {
      final src = img.Image(width: 900, height: 1200);
      img.fill(src, color: img.ColorRgb8(180, 160, 140));
      final r = await ShrinkEngine.shrinkImage(ShrinkRequest(
        sourceBytes: Uint8List.fromList(img.encodeJpg(src)),
        targetWidth: photo.targetWidthPx,
        targetHeight: photo.targetHeightPx,
        minKb: photo.minSizeKb,
        maxKb: photo.maxSizeKb,
        targetDpi: photo.targetDpi,
      ));
      final report = ComplianceChecker.check(photo, r.outputBytes);
      expect(report.allPassed, isTrue,
          reason:
              report.checks.map((c) => '${c.label}: ${c.value}').join('; '));
    });

    test('wrong pixel size is caught (no longer trusts the engine)', () {
      final report = ComplianceChecker.check(photo, jpg(600, 800));
      final px = report.checks.firstWhere((c) => c.label == 'Pixel size');
      expect(px.passed, isFalse);
      expect(px.value, startsWith('600 × 800 px'));
      expect(report.allPassed, isFalse);
    });

    test('60 KB of spaces is not accepted as a PDF', () {
      final fake = Uint8List.fromList(List.filled(60 * 1024, 32));
      final report = ComplianceChecker.check(pdfSlot, fake);
      expect(report.checks.first.passed, isFalse);
      expect(report.allPassed, isFalse);
    });

    test('real multi-page PDF passes and its pages are counted', () async {
      final page = jpg(300, 400);
      final r = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
          pageImagesBytes: [page, page, page], minKb: 50, maxKb: 300));
      final report = ComplianceChecker.check(pdfSlot, r.pdfBytes);
      expect(report.allPassed, isTrue);
      expect(report.checks.firstWhere((c) => c.label == 'Pages').value, '3');
    });
  });

  testWidgets('HONEST-2: a PDF that already fits is kept byte-for-byte',
      (tester) async {
    final pad = 'x' * (80 * 1024);
    final pdf = Uint8List.fromList(latin1
        .encode('%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
            '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n'
            '3 0 obj << /Type /Page /Parent 2 0 R >> endobj\n% $pad\n%%EOF\n'));
    await tester.pumpWidget(app(StudioEditorScreen(
        preset: pdfSlot, initialFiles: [InputFile(pdf, 'marksheet.pdf')])));
    await tester.pumpAndSettle();
    expect(find.textContaining('kept exactly as it is'), findsOneWidget);

    await tester.tap(find.text('Fit to portal spec'));
    await tester.pumpAndSettle();
    expect(find.text('Result'), findsOneWidget);
    expect(find.text('Size, format and pages match the portal rules'),
        findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('kept exactly as you uploaded it'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(
        find.textContaining('kept exactly as you uploaded it'), findsOneWidget);
  });

  testWidgets('HONEST-3: PDF slot accepts several pages and can add more',
      (tester) async {
    final page = jpg(300, 400);
    await tester.pumpWidget(app(StudioEditorScreen(
      preset: pdfSlot,
      initialFiles: [InputFile(page, 'p1.jpg'), InputFile(page, 'p2.jpg')],
    )));
    await tester.pumpAndSettle();
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('Page 2'), findsOneWidget);
    expect(find.text('Add page'), findsOneWidget);
    expect(find.textContaining('Text in the PDF will not be selectable'),
        findsOneWidget);
  });

  testWidgets('HONEST-3b: a single PDF over the limit says its text is kept',
      (tester) async {
    final d = pw.Document();
    d.addPage(pw.Page(build: (_) => pw.Text('Big PDF')));
    final pdf = await d.save();
    const tiny = PortalPreset(
      presetId: 'test_tiny_pdf',
      category: 'Test',
      portalName: 'Test',
      slotName: 'PDF',
      docFormat: 'PDF',
      targetWidthPx: 1240,
      targetHeightPx: 1754,
      targetDpi: 150,
      minSizeKb: 0,
      maxSizeKb: 0,
    );
    await tester.pumpWidget(app(StudioEditorScreen(
        preset: tiny, initialFiles: [InputFile(pdf, 'big.pdf')])));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('its text, links and bookmarks stay as they are'),
        findsOneWidget);
    expect(find.textContaining('Text in the PDF will not be selectable'),
        findsNothing);
  });

  testWidgets('HONEST-3c: a big PDF is shrunk with its text kept',
      (tester) async {
    PdfTools.initializer = pdfrxInitialize;
    final pdf = (await tester.runAsync(() async {
      await PdfTools.ensureInitialized();
      final d = pw.Document();
      for (var i = 0; i < 2; i++) {
        final photo = img.Image(width: 1400, height: 1000);
        for (final p in photo) {
          p
            ..r = (p.x * 7 + p.y * 3 + i * 40) % 256
            ..g = (p.x * p.y + i) % 256
            ..b = (p.y * 11) % 256;
        }
        d.addPage(pw.Page(
            build: (_) => pw.Column(children: [
                  pw.Text('Marksheet page ${i + 1}'),
                  pw.Image(
                      pw.MemoryImage(Uint8List.fromList(img.encodePng(photo))),
                      width: 300,
                      height: 215),
                ])));
      }
      return d.save();
    }))!;
    const slot = PortalPreset(
      presetId: 'test_pdf_300',
      category: 'Test',
      portalName: 'Test',
      slotName: 'PDF',
      docFormat: 'PDF',
      targetWidthPx: 1240,
      targetHeightPx: 1754,
      targetDpi: 150,
      minSizeKb: 20,
      maxSizeKb: 300,
    );
    expect(pdf.length, greaterThan(300 * 1024));
    await tester.pumpWidget(app(StudioEditorScreen(
        preset: slot, initialFiles: [InputFile(pdf, 'marks.pdf')])));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fit to portal spec'));
    await pumpUntilFound(tester, find.text('Result'),
        timeout: const Duration(seconds: 90));
    expect(find.text('Size, format and pages match the portal rules'),
        findsOneWidget);
    final out = tester
        .widget<VerificationReportScreen>(find.byType(VerificationReportScreen))
        .result
        .outputBytes;
    expect(out.length, lessThanOrEqualTo(300 * 1024));
    final text = (await tester.runAsync(() async {
      final d = await PdfDocument.openData(out);
      try {
        return [for (final p in d.pages) (await p.loadText())?.fullText ?? ''];
      } finally {
        await d.dispose();
      }
    }))!;
    expect(text, hasLength(2));
    expect(text[0], contains('Marksheet page 1'));
    expect(text[1], contains('Marksheet page 2'));
  });

  testWidgets('HONEST-4: shared-file pick mode returns the chosen document',
      (tester) async {
    PortalPreset? picked;
    await tester.pumpWidget(app(HomeSearchScreen(
      pickTitle: 'Which document is this?',
      pickMessage: 'You shared "photo.jpg".',
      onPick: (p) => picked = p,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Which document is this?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'SSC MTS');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Passport Photograph').first);
    await tester.pumpAndSettle();
    expect(picked?.presetId, 'ssc_mts_photo');
  });

  testWidgets('HONEST-5: a long name is not shrunk far below the date',
      (tester) async {
    await tester.runAsync(() async {
      // Height of dark ink in a row band of the rendered strip.
      Future<int> inkHeight(String name, int fromY, int toY) async {
        final png = await SlateRenderer.renderPng(
            name: name, date: '17-11-2026', widthPx: 413, heightPx: 96);
        final im = img.decodePng(png)!;
        int top = 999, bottom = -1;
        for (int y = fromY; y < toY; y++) {
          for (int x = 0; x < im.width; x++) {
            if (im.getPixel(x, y).r < 100) {
              if (y < top) top = y;
              if (y > bottom) bottom = y;
            }
          }
        }
        return bottom < 0 ? 0 : bottom - top;
      }

      const longName = 'SUVRANEEL PAUL CHAKRABORTY LONGNAME';
      final nameH = await inkHeight(longName, 3, 48);
      final dateH = await inkHeight(longName, 48, 94);
      expect(nameH, greaterThan(0));
      // Same font size for both lines (allow glyph-shape differences).
      expect((nameH - dateH).abs(), lessThanOrEqualTo(3),
          reason: 'name ink $nameH px vs date ink $dateH px');
    });
  });
}
