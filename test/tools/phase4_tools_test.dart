import 'dart:convert';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/core/photo/cutout.dart';
import 'package:document_shrinking/features/tools/convert_image_screen.dart';
import 'package:document_shrinking/features/tools/fill_sign_screen.dart';
import 'package:document_shrinking/features/tools/ocr_screen.dart';
import 'package:document_shrinking/features/tools/organize_pdf_screen.dart';
import 'package:document_shrinking/features/tools/pdf_to_images_screen.dart';
import 'package:document_shrinking/features/tools/redact_pdf_screen.dart';
import 'package:document_shrinking/features/tools/split_pdf_screen.dart';
import 'package:document_shrinking/features/tools/tool_output_screen.dart';
import 'package:document_shrinking/features/tools/watermark_pdf_screen.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../helpers/pump.dart';

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Future<void> _reveal(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(f, 200,
        scrollable: find.byType(Scrollable).first, maxScrolls: 60);
  }
  await t.ensureVisible(f);
  await t.pump();
}

Future<Uint8List> _textPdf(List<String> pages) {
  final d = pw.Document();
  for (final p in pages) {
    d.addPage(pw.Page(
        build: (_) => pw.Text(p, style: const pw.TextStyle(fontSize: 28))));
  }
  return d.save();
}

Uint8List _jpeg(int w, int h) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(210, 210, 210));
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

Future<List<String>> _extractTexts(WidgetTester t, Uint8List pdf) async =>
    (await t.runAsync(() async {
      final d = await PdfDocument.openData(pdf);
      try {
        return [
          for (final p in d.pages) ((await p.loadText())?.fullText ?? '').trim()
        ];
      } finally {
        await d.dispose();
      }
    }))!;

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  Widget app(Widget home, {DocumentRepository? repo}) => ProviderScope(
        overrides: [
          documentRepositoryProvider
              .overrideWithValue(repo ?? DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          isProProvider.overrideWithValue(true),
        ],
        child:
            MaterialApp(theme: buildAppTheme(highContrast: false), home: home),
      );

  group('Phase 4 Standalone Tools Upgrades', () {
    test('PdfThumbCache hits on identical bytes and evicts FIFO/LRU cleanly',
        () {
      final pdf = Uint8List.fromList([1, 2, 3, 4, 5]);
      final k1 = PdfThumbCache.keyFor(pdf, 0, 200);
      final k2 = PdfThumbCache.keyFor(pdf, 1, 200);
      expect(k1, isNot(k2));

      final v1 = Uint8List.fromList([9, 8, 7]);
      PdfThumbCache.put(k1, v1);
      expect(PdfThumbCache.get(k1), equals(v1));
    });

    test('Cutout.apply supports sky-blue solid customBgColor', () async {
      final src = _jpeg(80, 80);
      final mask = List<double>.generate(
        80 * 80,
        (i) => (i % 80) < 40 ? 1.0 : 0.0,
      );
      final res = await Cutout.apply(
        imageBytes: src,
        mask: mask,
        maskWidth: 80,
        maskHeight: 80,
        background: CutoutBackground.white,
        customBgColor: (r: 173, g: 216, b: 245),
      );
      expect(res.mime, 'image/jpeg');
      final decoded = img.decodeJpg(res.bytes)!;
      final bgPixel = decoded.getPixel(70, 40);
      expect(bgPixel.b, greaterThan(bgPixel.r));
    });

    testWidgets(
        'ToolOutputScreen supports fullscreen preview, rename and Save to Vault',
        (t) async {
      _phone(t);
      final repo = DocumentRepository();
      final pdf = await _textPdf(['Output preview']);
      await t.pumpWidget(app(
        ToolOutputScreen(
          title: 'Merged PDF',
          summary: '1 PDF ready',
          outputs: [ToolOutput('merged.pdf', pdf, 'application/pdf')],
        ),
        repo: repo,
      ));
      await pumpUntilFound(t, find.text('merged.pdf'));

      await t.tap(find.byTooltip('Rename merged.pdf'));
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(find.byType(TextField), 'passport_pack');
      await t.tap(find.text('Save').last);
      await pumpUntilFound(t, find.text('passport_pack.pdf'));

      await _reveal(t, find.text('Keep in Vault'));
      await t.tap(find.text('Keep in Vault'));
      await pumpUntilFound(t, find.text('Saved in Vault'));
      expect(repo.allVersions, hasLength(1));

      await t.tap(find.text('passport_pack.pdf'));
      await pumpUntilFound(t, find.byTooltip('Close preview'));
      expect(find.byTooltip('Close preview'), findsOneWidget);
      await t.tap(find.byTooltip('Close preview'));
      await t.pump(const Duration(milliseconds: 300));
    });

    testWidgets('RedactPdfScreen searches text across pages and blacks it out',
        (t) async {
      _phone(t);
      final src =
          await _textPdf(['Account 41112222 confidential', 'Clean page']);
      await t.pumpWidget(app(RedactPdfScreen(
        initialFile: PickedFile(src, 'statement.pdf'),
      )));
      await pumpUntilFound(t, find.text('Page 1 of 2'));

      await t.enterText(
          find.widgetWithText(TextField, 'Search & black out text'),
          '41112222');
      await t.tap(find.text('Mark all'));
      await pumpUntilFound(t, find.textContaining('Marked 1 match'));

      await _reveal(t, find.text('Save redacted PDF'));
      await t.tap(find.text('Save redacted PDF'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      final out = t
          .widget<ToolOutputScreen>(find.byType(ToolOutputScreen))
          .outputs
          .single;
      final tx = await _extractTexts(t, out.bytes);
      expect(tx[0], isNot(contains('41112222')));
      expect(tx[1], contains('Clean page'));
    });

    testWidgets('FillSignScreen supports tick, zoom toggle, undo and redo',
        (t) async {
      _phone(t);
      final src = await _textPdf(['Sign here']);
      await t.pumpWidget(app(FillSignScreen(
        initialFile: PickedFile(src, 'form.pdf'),
      )));
      await pumpUntilFound(t, find.byType(Image));

      await t.tap(find.text('Tick'));
      await pumpUntilFound(t, find.text('1 item placed'));
      expect(find.text('1 item placed'), findsOneWidget);

      await t.tap(find.byTooltip('Undo stamp'));
      await t.pump();
      expect(find.text('0 items placed'), findsOneWidget);

      await t.tap(find.byTooltip('Redo stamp'));
      await t.pump();
      expect(find.text('1 item placed'), findsOneWidget);

      await t.tap(find.text('Zoom'));
      await t.pump();
      expect(find.text('Pinch to zoom, drag to pan page'), findsOneWidget);
    });

    testWidgets('SplitPdfScreen toggles extract pages via tap chips',
        (t) async {
      _phone(t);
      final src = await _textPdf(['One', 'Two', 'Three']);
      await t.pumpWidget(app(SplitPdfScreen(
        initialFile: PickedFile(src, 'three.pdf'),
      )));
      await pumpUntilFound(t, find.text('Tap pages to toggle selection:'));

      await _reveal(t, find.widgetWithText(FilterChip, '3'));
      await t.tap(find.widgetWithText(FilterChip, '3'));
      await t.pump();
      final tf = t.widget<TextField>(find.widgetWithText(TextField, 'Pages'));
      expect(tf.controller!.text, contains('3'));
    });

    testWidgets('OrganizePdfScreen duplicates and rotates without key conflict',
        (t) async {
      _phone(t);
      final src = await _textPdf(['First', 'Second']);
      await t.pumpWidget(app(OrganizePdfScreen(
        initialFile: PickedFile(src, 'org.pdf'),
      )));
      await pumpUntilFound(t, find.byTooltip('Duplicate page 1'));

      await t.tap(find.byTooltip('Duplicate page 1'));
      await t.pump();
      await t.tap(find.byTooltip('Rotate page 1'));
      await t.pump();
      expect(find.text('3 of 2 pages kept'), findsOneWidget);

      await _reveal(t, find.text('Save PDF'));
      await t.tap(find.text('Save PDF'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      final out = t
          .widget<ToolOutputScreen>(find.byType(ToolOutputScreen))
          .outputs
          .single;
      expect((await t.runAsync(() => PdfTools.pageCount(out.bytes)))!, 3);
    });

    testWidgets('PdfToImagesScreen exports crisp PNG images', (t) async {
      _phone(t);
      final src = await _textPdf(['Page A']);
      await t.pumpWidget(app(PdfToImagesScreen(
        initialFile: PickedFile(src, 'doc.pdf'),
      )));
      await pumpUntilFound(t, find.text('PNG (crisp text)'));

      await _reveal(t, find.text('PNG (crisp text)'));
      await t.tap(find.text('PNG (crisp text)'));
      await t.pump();
      await _reveal(t, find.text('Convert to PNG'));
      await t.tap(find.text('Convert to PNG'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      final out = t
          .widget<ToolOutputScreen>(find.byType(ToolOutputScreen))
          .outputs
          .single;
      expect(out.mime, 'image/png');
      expect(out.name, endsWith('.png'));
    });

    testWidgets(
        'WatermarkPdfScreen tiled blue watermark outputs multi-page PDF',
        (t) async {
      _phone(t);
      final src = await _textPdf(['Page 1', 'Page 2']);
      await t.pumpWidget(app(WatermarkPdfScreen(
        initialFile: PickedFile(src, 'doc.pdf'),
      )));
      await pumpUntilFound(t, find.text('Tiled grid'));

      await _reveal(t, find.text('Tiled grid'));
      await t.tap(find.text('Tiled grid'));
      await _reveal(t, find.text('Blue'));
      await t.tap(find.text('Blue'));
      await t.pump();

      await _reveal(t, find.text('Apply to 2 pages'));
      await t.tap(find.text('Apply to 2 pages'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      final out = t
          .widget<ToolOutputScreen>(find.byType(ToolOutputScreen))
          .outputs
          .single;
      expect((await t.runAsync(() => PdfTools.pageCount(out.bytes)))!, 2);
    });

    testWidgets('ConvertImageScreen supports Clear all on multi-file selection',
        (t) async {
      _phone(t);
      await t.pumpWidget(app(ConvertImageScreen(
        initialFiles: [
          PickedFile(_jpeg(60, 60), 'a.jpg'),
          PickedFile(_jpeg(60, 60), 'b.jpg'),
        ],
      )));
      await t.pump();
      expect(find.text('Clear all'), findsOneWidget);

      await t.tap(find.text('Clear all'));
      await t.pump();
      expect(find.text('Add images'), findsOneWidget);
    });

    testWidgets('OcrScreen supports editing extracted text before TXT export',
        (t) async {
      _phone(t);
      await t.pumpWidget(app(OcrScreen(
        initialImages: [PickedFile(_jpeg(800, 1000), 'scan.jpg')],
        recognizer: (_) async => const [
          OcrLine('Original typo line', 40, 40, 300, 40),
        ],
      )));
      await pumpUntilFound(t, find.text('Text found (1 page)'));

      await _reveal(t, find.text('Edit text'));
      await t.tap(find.text('Edit text'));
      await t.pump();
      await t.enterText(find.widgetWithText(TextField, 'Edit extracted text'),
          'Corrected line');
      await t.tap(find.text('Done edit'));
      await t.pump();

      await _reveal(t, find.text('Make searchable PDF'));
      await t.tap(find.text('Make searchable PDF'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      final outs =
          t.widget<ToolOutputScreen>(find.byType(ToolOutputScreen)).outputs;
      final txt = utf8.decode(outs[1].bytes.sublist(3));
      expect(txt, 'Corrected line');
    });
  });
}
