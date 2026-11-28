import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/features/tools/ocr_screen.dart';
import 'package:document_shrinking/features/tools/redact_pdf_screen.dart';
import 'package:document_shrinking/features/tools/remove_bg_screen.dart';
import 'package:document_shrinking/features/tools/straighten_screen.dart';
import 'package:document_shrinking/features/tools/tool_output_screen.dart';
import 'package:document_shrinking/features/tools/unlock_pdf_screen.dart';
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

/// These tests check what the tools make, so the user has SnapSpec Pro (no
/// ad step). The free-use and ad rules are tested in monetization_test.
Widget app(Widget home, {bool pro = true}) => ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        adServiceProvider.overrideWithValue(NoAdService()),
        connectivityCheckProvider.overrideWithValue(() async => true),
        isProProvider.overrideWithValue(pro),
      ],
      child: MaterialApp(theme: buildAppTheme(highContrast: false), home: home),
    );

void phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Future<void> reveal(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(f, 200,
        scrollable: find.byType(Scrollable).first, maxScrolls: 60);
  }
  await t.ensureVisible(f);
  await t.pump();
}

Future<void> tapAndWait(WidgetTester t, Finder f, Finder until) async {
  await reveal(t, f);
  await t.tap(f);
  await pumpUntilFound(t, until, timeout: const Duration(seconds: 20));
  expect(until, findsWidgets);
}

List<ToolOutput> outputsOf(WidgetTester t) =>
    t.widget<ToolOutputScreen>(find.byType(ToolOutputScreen)).outputs;

Future<Uint8List> textPdf(List<String> pages) {
  final d = pw.Document();
  for (final p in pages) {
    d.addPage(pw.Page(
        build: (_) => pw.Text(p, style: const pw.TextStyle(fontSize: 30))));
  }
  return d.save();
}

Future<List<String>> texts(WidgetTester t, Uint8List pdf) async =>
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

Uint8List jpeg(int w, int h) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(240, 240, 240));
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  testWidgets('OCR: text shows, copies, and becomes a searchable PDF + txt',
      (t) async {
    phone(t);
    Future<List<OcrLine>> fake(Uint8List _) async => const [
          OcrLine('Lease agreement', 100, 100, 600, 60),
          OcrLine('Rent 1200 per month', 100, 200, 700, 60),
        ];
    await t.pumpWidget(app(OcrScreen(
        initialImages: [PickedFile(jpeg(1240, 1754), 'page.jpg')],
        recognizer: fake)));
    await pumpUntilFound(t, find.text('Text found (1 page)'));
    expect(find.textContaining('Rent 1200 per month'), findsOneWidget);
    await tapAndWait(
        t, find.text('Make searchable PDF'), find.byType(ToolOutputScreen));
    final outs = outputsOf(t);
    expect(outs.map((o) => o.name),
        ['searchable_snapspec.pdf', 'text_snapspec.txt']);
    expect((await texts(t, outs[0].bytes)).single, contains('Lease agreement'));
    final txt = utf8.decode(outs[1].bytes.sublist(3)); // skip BOM
    expect(txt, 'Lease agreement\nRent 1200 per month');
  });

  testWidgets('OCR: a page with no text says so', (t) async {
    phone(t);
    await t.pumpWidget(app(OcrScreen(
        initialImages: [PickedFile(jpeg(400, 600), 'blank.jpg')],
        recognizer: (_) async => const [])));
    await pumpUntilFound(t, find.textContaining('No text found'));
    expect(find.textContaining('No text found'), findsWidgets);
  });

  testWidgets('Straighten: default corners give a JPEG', (t) async {
    phone(t);
    await t.pumpWidget(app(StraightenScreen(
        initialPhoto: PickedFile(jpeg(1000, 1400), 'tilted.jpg'))));
    await pumpUntilFound(t, find.text('Drag the corners to the page'));
    await tapAndWait(t, find.text('Straighten'), find.byType(ToolOutputScreen));
    final out = outputsOf(t).single;
    expect(out.name, 'tilted_straight.jpg');
    expect(img.decodeJpg(out.bytes), isNotNull);
  });

  testWidgets('Remove background: transparent PNG from the mask', (t) async {
    phone(t);
    Future<List<double>?> half(Uint8List _, int w, int h) async => [
          for (var y = 0; y < h; y++)
            for (var x = 0; x < w; x++) x < w / 2 ? 1.0 : 0.0
        ];
    await t.pumpWidget(app(RemoveBackgroundScreen(
        initialPhoto: PickedFile(jpeg(200, 160), 'me.jpg'), segmenter: half)));
    await pumpUntilFound(t, find.text('New background'));
    await tapAndWait(
        t, find.text('Remove background').last, find.byType(ToolOutputScreen));
    final out = outputsOf(t).single;
    expect(out.mime, 'image/png');
    final im = img.decodePng(out.bytes)!;
    expect(im.getPixel(20, 80).a, 255);
    expect(im.getPixel(180, 80).a, 0);
    expect(find.textContaining('passports'), findsOneWidget);
  });

  testWidgets('Remove background: model unavailable is explained', (t) async {
    phone(t);
    await t.pumpWidget(app(RemoveBackgroundScreen(
        initialPhoto: PickedFile(jpeg(200, 160), 'me.jpg'),
        segmenter: (_, __, ___) async => throw Exception('module missing'))));
    await pumpUntilFound(t, find.text('New background'));
    await reveal(t, find.text('Remove background').last);
    await t.tap(find.text('Remove background').last);
    await pumpUntilFound(t, find.textContaining('Google Play services'));
    expect(find.byType(ToolOutputScreen), findsNothing);
  });

  testWidgets('Unlock: wrong password shows an error, right one unlocks',
      (t) async {
    phone(t);
    final locked = File('test/fixtures/locked_secret.pdf').readAsBytesSync();
    await t.pumpWidget(
        app(UnlockPdfScreen(initialFile: PickedFile(locked, 'bank.pdf'))));
    await pumpUntilFound(t, find.textContaining('Password-protected'));
    await t.enterText(find.widgetWithText(TextField, 'PDF password'), 'wrong');
    await t.tap(find.text('Remove password'));
    await pumpUntilFound(t, find.textContaining('password isn'));
    expect(find.byType(ToolOutputScreen), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'PDF password'), 'secret');
    await tapAndWait(
        t, find.text('Remove password'), find.byType(ToolOutputScreen));
    final out = outputsOf(t).single;
    expect(out.name, 'bank_unlocked.pdf');
    expect(await texts(t, out.bytes), ['Secret page one']);
  });

  testWidgets('Unlock: an unprotected PDF needs nothing', (t) async {
    phone(t);
    await t.pumpWidget(app(UnlockPdfScreen(
        initialFile: PickedFile(await textPdf(['open']), 'open.pdf'))));
    await pumpUntilFound(t, find.text('This PDF has no password'));
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });

  testWidgets('Redact: dragging a box removes the text underneath', (t) async {
    phone(t);
    final src = await textPdf(['Card 4111 1111', 'Second page']);
    await t.pumpWidget(
        app(RedactPdfScreen(initialFile: PickedFile(src, 'card.pdf'))));
    await pumpUntilFound(t, find.text('Page 1 of 2'));
    await pumpUntilFound(t, find.byType(Image));
    final page = find.byType(Image).first;
    final r = t.getRect(page);
    // Drag across the top fifth of the page (where the text is).
    await t.dragFrom(
        r.topLeft + const Offset(2, 2), Offset(r.width - 4, r.height * 0.2));
    await t.pump();
    expect(find.text('Undo last box on this page'), findsOneWidget);
    await tapAndWait(
        t, find.text('Save redacted PDF'), find.byType(ToolOutputScreen));
    final tx = await texts(t, outputsOf(t).single.bytes);
    expect(tx[0], isNot(contains('4111')));
    expect(tx[1], 'Second page');
  });

  testWidgets('Redact: a tap is not a box', (t) async {
    phone(t);
    await t.pumpWidget(app(RedactPdfScreen(
        initialFile: PickedFile(await textPdf(['x']), 'x.pdf'))));
    await pumpUntilFound(t, find.byType(Image));
    await t.tap(find.byType(Image).first);
    await t.pump();
    expect(find.text('Drag across text to black it out'), findsOneWidget);
  });

  testWidgets('Watermark: every page is marked; numbers alone work too',
      (t) async {
    phone(t);
    final src = await textPdf(['a', 'b', 'c']);
    await t.pumpWidget(
        app(WatermarkPdfScreen(initialFile: PickedFile(src, 'doc.pdf'))));
    await pumpUntilFound(t, find.text('Apply to 3 pages'));
    await tapAndWait(
        t, find.text('Apply to 3 pages'), find.byType(ToolOutputScreen));
    expect(find.text('Watermark added'), findsOneWidget);
    final out = outputsOf(t).single.bytes;
    expect((await t.runAsync(() => PdfTools.pageCount(out)))!, 3);
    // Grey pixels from the watermark exist in the middle of page 1.
    final jpg = (await t
            .runAsync(() => PdfTools.renderPages(out, dpi: 40, pages: [0])))!
        .first;
    final im = img.decodeJpg(jpg)!;
    var grey = 0;
    for (final p in im) {
      if (p.r < 230 && p.r > 120) grey++;
    }
    expect(grey, greaterThan(50));
    // Latin watermark is real text: the page text stays selectable and no
    // "saved as an image" warning is shown.
    expect(t.widget<ToolOutputScreen>(find.byType(ToolOutputScreen)).warnings,
        isEmpty);
    final pageTexts = await texts(t, out);
    for (final (i, s) in ['a', 'b', 'c'].indexed) {
      expect(pageTexts[i], contains(s));
      expect(pageTexts[i], contains('COPY'));
    }
  });

  testWidgets('Watermark: long PDFs work with a Latin watermark', (t) async {
    phone(t);
    final src = await textPdf([for (var i = 0; i < 70; i++) 'p$i']);
    await t.pumpWidget(
        app(WatermarkPdfScreen(initialFile: PickedFile(src, 'long.pdf'))));
    await pumpUntilFound(t, find.text('Apply to 70 pages'));
    await tapAndWait(
        t, find.text('Apply to 70 pages'), find.byType(ToolOutputScreen));
    final out = outputsOf(t).single.bytes;
    expect((await t.runAsync(() => PdfTools.pageCount(out)))!, 70);
  });

  testWidgets('Watermark: non-Latin text is laid on top; pages keep their text',
      (t) async {
    phone(t);
    final src = await textPdf(['a']);
    await t.pumpWidget(
        app(WatermarkPdfScreen(initialFile: PickedFile(src, 'doc.pdf'))));
    await pumpUntilFound(t, find.text('Apply to 1 pages'));
    await t.enterText(find.byType(TextField).first, 'गोपनीय');
    await t.pump();
    await tapAndWait(
        t, find.text('Apply to 1 pages'), find.byType(ToolOutputScreen));
    final screen = t.widget<ToolOutputScreen>(find.byType(ToolOutputScreen));
    // The watermark is a picture on top; the page itself is not redrawn.
    expect(screen.warnings, isEmpty);
    final out = screen.outputs.single.bytes;
    expect((await t.runAsync(() => PdfTools.pageCount(out)))!, 1);
    expect(await texts(t, out), contains(contains('a')));
  });

  testWidgets('Watermark: nothing chosen keeps the button off', (t) async {
    phone(t);
    await t.pumpWidget(app(WatermarkPdfScreen(
        initialFile: PickedFile(await textPdf(['a']), 'doc.pdf'))));
    await pumpUntilFound(t, find.text('Watermark'));
    await t.tap(find.widgetWithText(SwitchListTile, 'Watermark'));
    await t.pump();
    expect(find.text('Turn on a watermark or page numbers'), findsOneWidget);
    await reveal(t, find.widgetWithText(SwitchListTile, 'Page numbers'));
    await t.tap(find.widgetWithText(SwitchListTile, 'Page numbers'));
    await t.pump();
    await tapAndWait(
        t, find.text('Apply to 1 pages'), find.byType(ToolOutputScreen));
    expect(find.text('Page numbers added'), findsOneWidget);
  });

  group('Accessibility', () {
    Future<Map<String, Widget>> screens() async {
      final pdf = await textPdf(['a', 'b']);
      final locked = File('test/fixtures/locked_secret.pdf').readAsBytesSync();
      return {
        'OCR empty': const OcrScreen(),
        'Straighten':
            StraightenScreen(initialPhoto: PickedFile(jpeg(600, 800), 'a.jpg')),
        'Remove bg': RemoveBackgroundScreen(
            initialPhoto: PickedFile(jpeg(300, 300), 'a.jpg'),
            segmenter: (_, __, ___) async => null),
        'Unlock': UnlockPdfScreen(initialFile: PickedFile(locked, 'l.pdf')),
        'Redact': RedactPdfScreen(initialFile: PickedFile(pdf, 'a.pdf')),
        'Watermark': WatermarkPdfScreen(initialFile: PickedFile(pdf, 'a.pdf')),
      };
    }

    testWidgets('guidelines pass', (t) async {
      phone(t);
      for (final e in (await screens()).entries) {
        final h = t.ensureSemantics();
        await t.pumpWidget(app(e.value));
        await t.pump();
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 700)));
        // Let enable/disable colour animations finish before measuring.
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 1));
        await expectLater(t, meetsGuideline(androidTapTargetGuideline),
            reason: e.key);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline),
            reason: e.key);
        await expectLater(t, meetsGuideline(textContrastGuideline),
            reason: e.key);
        h.dispose();
      }
    });

    testWidgets('200 % text lays out', (t) async {
      phone(t);
      for (final e in (await screens()).entries) {
        await t.pumpWidget(ProviderScope(
          overrides: [
            documentRepositoryProvider.overrideWithValue(DocumentRepository()),
            adServiceProvider.overrideWithValue(NoAdService()),
            connectivityCheckProvider.overrideWithValue(() async => true),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!),
            home: e.value,
          ),
        ));
        await t.pump();
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 700)));
        await t.pump();
        expect(t.takeException(), isNull, reason: e.key);
      }
    });
  });
}
