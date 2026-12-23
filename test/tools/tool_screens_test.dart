@Timeout(Duration(seconds: 180))
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/utils/compliance_checker.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/tools/convert_image_screen.dart';
import 'package:document_shrinking/features/tools/fill_sign_screen.dart';
import 'package:document_shrinking/features/tools/id_photo_screen.dart';
import 'package:document_shrinking/features/tools/images_to_pdf_screen.dart';
import 'package:document_shrinking/features/tools/merge_pdf_screen.dart';
import 'package:document_shrinking/features/tools/organize_pdf_screen.dart';
import 'package:document_shrinking/features/tools/pdf_to_images_screen.dart';
import 'package:document_shrinking/features/tools/split_pdf_screen.dart';
import 'package:document_shrinking/features/tools/stamp_renderer.dart';
import 'package:document_shrinking/features/tools/tool_output_screen.dart';
import 'package:document_shrinking/features/tools/tools_screen.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../helpers/pump.dart';

late NoAdService ads;

/// These tests check what the tools make, so the user has SnapSpec Pro (no
/// ad step). The free-use and ad rules are tested in monetization_test.
Widget app(Widget home, {bool pro = true}) => ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        adServiceProvider.overrideWithValue(ads),
        connectivityCheckProvider.overrideWithValue(() async => true),
        isProProvider.overrideWithValue(pro),
      ],
      child: MaterialApp(theme: buildAppTheme(highContrast: false), home: home),
    );

Future<Uint8List> textPdf(String label, int pages) async {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(build: (_) => pw.Text('$label page ${i + 1}')));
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

Uint8List jpeg(int w, int h, {bool noisy = false}) {
  final im = img.Image(width: w, height: h);
  if (noisy) {
    final r = math.Random(5);
    for (final p in im) {
      p
        ..r = r.nextInt(256)
        ..g = r.nextInt(256)
        ..b = r.nextInt(256);
    }
  } else {
    img.fill(im, color: img.ColorRgb8(90, 140, 200));
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 92));
}

List<ToolOutput> outputsOf(WidgetTester t) =>
    t.widget<ToolOutputScreen>(find.byType(ToolOutputScreen)).outputs;

/// Phone-sized screen (411 x 914 logical), like a typical Android phone.
void phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

/// Scrolls the main list until [f] is built and visible.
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
  await t.pump();
  await t.tap(f);
  await pumpUntilFound(t, until, timeout: const Duration(seconds: 120));
  expect(until, findsWidgets);
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });
  setUp(() => ads = NoAdService());

  testWidgets('Tools tab lists every tool and opens them', (t) async {
    phone(t);
    await t.pumpWidget(app(const ToolsScreen()));
    await t.pump();
    for (final e in [...pdfTools, ...photoTools]) {
      await reveal(t, find.text(e.title));
      expect(find.text(e.title), findsOneWidget, reason: e.title);
    }
    await reveal(t, find.text('Merge PDFs'));
    await t.tap(find.text('Merge PDFs'));
    await t.pumpAndSettle();
    expect(find.byType(MergePdfScreen), findsOneWidget);
  });

  testWidgets('Home has a Tools tab', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeShell()));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Tools'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Scan document'), findsOneWidget);
  });

  testWidgets('Merge: two PDFs become one, in order', (t) async {
    phone(t);
    final a = await textPdf('A', 2), b = await textPdf('B', 3);
    await t.pumpWidget(app(MergePdfScreen(initialFiles: [
      PickedFile(a, 'a.pdf'),
      PickedFile(b, 'b.pdf'),
    ])));
    await pumpUntilFound(t, find.text('Merge 2 PDFs'));
    await tapAndWait(
        t, find.text('Merge 2 PDFs'), find.byType(ToolOutputScreen));
    expect(find.text('2 PDFs merged · 5 pages'), findsOneWidget);
    expect(await texts(t, outputsOf(t).single.bytes),
        ['A page 1', 'A page 2', 'B page 1', 'B page 2', 'B page 3']);
  });

  testWidgets('Merge: one PDF is not enough', (t) async {
    phone(t);
    await t.pumpWidget(app(MergePdfScreen(
        initialFiles: [PickedFile(await textPdf('A', 1), 'a.pdf')])));
    await pumpUntilFound(t, find.text('a.pdf'));
    expect(find.text('Add at least two PDFs'), findsOneWidget);
    final btn = t.widget<FilledButton>(find.byType(FilledButton));
    expect(btn.onPressed, isNull);
  });

  testWidgets('Split: extract pages, bad ranges show an error', (t) async {
    phone(t);
    await t.pumpWidget(app(SplitPdfScreen(
        initialFile: PickedFile(await textPdf('S', 5), 'doc.pdf'))));
    await pumpUntilFound(t,
        find.text('5 pages · ${formatBytes((await textPdf('S', 5)).length)}'));
    await t.enterText(find.widgetWithText(TextField, 'Pages'), '9');
    await t.tap(find.text('Extract pages'));
    await t.pump();
    expect(find.textContaining('has 5 pages'), findsOneWidget);
    expect(find.byType(ToolOutputScreen), findsNothing);

    await t.enterText(find.widgetWithText(TextField, 'Pages'), '2-3');
    await tapAndWait(
        t, find.text('Extract pages'), find.byType(ToolOutputScreen));
    final out = outputsOf(t).single;
    expect(out.name, 'doc_pages_2-3.pdf');
    expect(await texts(t, out.bytes), ['S page 2', 'S page 3']);
  });

  testWidgets('Split: one PDF per page', (t) async {
    phone(t);
    await t.pumpWidget(app(SplitPdfScreen(
        initialFile: PickedFile(await textPdf('S', 3), 'doc.pdf'))));
    await pumpUntilFound(t, find.text('One PDF per page'));
    await t.tap(find.text('One PDF per page'));
    await t.pump();
    expect(find.text('You\'ll get 3 PDFs.'), findsOneWidget);
    await tapAndWait(t, find.text('Split PDF'), find.byType(ToolOutputScreen));
    final outs = outputsOf(t);
    expect(outs.map((o) => o.name),
        ['doc_part_1.pdf', 'doc_part_2.pdf', 'doc_part_3.pdf']);
    expect(await texts(t, outs[2].bytes), ['S page 3']);
  });

  testWidgets('Organise: remove and rotate, Save stays off until a change',
      (t) async {
    phone(t);
    await t.pumpWidget(app(OrganizePdfScreen(
        initialFile: PickedFile(await textPdf('O', 3), 'o.pdf'))));
    await pumpUntilFound(t, find.text('3 of 3 pages kept'));
    expect(find.text('Reorder, rotate or remove a page first'), findsOneWidget);
    await t.tap(find.byTooltip('Remove page 1'));
    await t.pump();
    await t.tap(find.byTooltip('Rotate page 1')); // former page 2
    await t.pump();
    expect(find.text('2 of 3 pages kept'), findsOneWidget);
    await tapAndWait(t, find.text('Save PDF'), find.byType(ToolOutputScreen));
    final pdf = outputsOf(t).single.bytes;
    final rot = (await t.runAsync(() async {
      final d = await PdfDocument.openData(pdf);
      final r = [for (final p in d.pages) p.rotation];
      await d.dispose();
      return r;
    }))!;
    expect(rot, [PdfPageRotation.clockwise90, PdfPageRotation.none]);
    final tx = await texts(t, pdf);
    expect(tx[1], 'O page 3');
  });

  testWidgets('Organise: deleting every page blocks saving', (t) async {
    phone(t);
    await t.pumpWidget(app(OrganizePdfScreen(
        initialFile: PickedFile(await textPdf('O', 1), 'o.pdf'))));
    await pumpUntilFound(t, find.byTooltip('Remove page 1'));
    await t.tap(find.byTooltip('Remove page 1'));
    await t.pump();
    expect(find.text('Keep at least one page'), findsOneWidget);
  });

  testWidgets('PDF to images: chosen pages become JPGs', (t) async {
    phone(t);
    await t.pumpWidget(app(PdfToImagesScreen(
        initialFile: PickedFile(await textPdf('I', 3), 'img.pdf'))));
    await pumpUntilFound(t, find.text('Small (100 DPI)'));
    await t.tap(find.text('Small (100 DPI)'));
    await t.enterText(find.widgetWithText(TextField, 'Pages'), '3, 1');
    await tapAndWait(
        t, find.text('Convert to JPG'), find.byType(ToolOutputScreen));
    final outs = outputsOf(t);
    expect(outs.map((o) => o.name), ['img_page_3.jpg', 'img_page_1.jpg']);
    final dims = ComplianceChecker.jpegDimensions(outs.first.bytes)!;
    expect(dims.$1, closeTo(595 * 100 / 72, 2));
  });

  testWidgets('Images to PDF: reorder/remove pages, Letter size', (t) async {
    phone(t);
    await t.pumpWidget(app(ImagesToPdfScreen(initialImages: [
      PickedFile(jpeg(800, 1100), 'a.jpg'),
      PickedFile(jpeg(1100, 800), 'b.jpg'),
      PickedFile(jpeg(600, 600), 'c.jpg'),
    ])));
    await t.pump();
    expect(find.text('Pages (3)'), findsOneWidget);
    await t.tap(find.byTooltip('Remove page 3'));
    await t.pump();
    await t.tap(find.text('US Letter'));
    await t.pump();
    await tapAndWait(t, find.text('Make PDF'), find.byType(ToolOutputScreen));
    expect(find.text('PDF ready · 2 pages'), findsOneWidget);
    final sizes = (await t
        .runAsync(() => PdfTools.pageSizes(outputsOf(t).single.bytes)))!;
    expect(sizes[0].width, closeTo(612, 0.5)); // portrait Letter
    expect(sizes[1].width, closeTo(792, 0.5)); // landscape Letter
  });

  testWidgets('Images to PDF: size limit is met', (t) async {
    phone(t);
    await t.pumpWidget(app(ImagesToPdfScreen(initialImages: [
      PickedFile(jpeg(1600, 2200, noisy: true), 'a.jpg'),
      PickedFile(jpeg(1600, 2200, noisy: true), 'b.jpg'),
    ])));
    await t.pump();
    await reveal(t, find.text('Under 500 KB'));
    await t.tap(find.text('Under 500 KB'));
    await t.pump();
    expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Under 500 KB'))
            .selected,
        isTrue);
    await tapAndWait(t, find.text('Make PDF'), find.byType(ToolOutputScreen));
    expect(outputsOf(t).single.bytes.length, lessThanOrEqualTo(500 * 1024));
  });

  testWidgets('Convert: PNG to JPG under a limit', (t) async {
    phone(t);
    final png =
        Uint8List.fromList(img.encodePng(img.Image(width: 900, height: 600)));
    await t.pumpWidget(
        app(ConvertImageScreen(initialFiles: [PickedFile(png, 'shot.png')])));
    await t.pump();
    await reveal(t, find.text('Under 100 KB'));
    await t.tap(find.text('Under 100 KB'));
    await t.pump();
    await tapAndWait(
        t, find.text('Convert 1 to JPG'), find.byType(ToolOutputScreen));
    final out = outputsOf(t).single;
    expect(out.name, 'shot_snapspec.jpg');
    expect(out.mime, 'image/jpeg');
    expect(out.bytes.length, lessThanOrEqualTo(100 * 1024));
    expect(ComplianceChecker.jpegDimensions(out.bytes), (900, 600));
  });

  testWidgets('Fill & sign: a date stamp lands on page 1 only', (t) async {
    phone(t);
    await t.pumpWidget(app(FillSignScreen(
        initialFile: PickedFile(await textPdf('F', 2), 'form.pdf'))));
    await pumpUntilFound(t, find.text('Page 1 of 2'));
    await pumpUntilFound(t, find.text('Date'));
    await t.tap(find.text('Date'));
    await pumpUntilFound(t, find.byTooltip('Delete selected item'));
    await tapAndWait(
        t, find.text('Save signed PDF'), find.byType(ToolOutputScreen));
    expect(find.text('1 item added on 1 page'), findsOneWidget);
    final tx = await texts(t, outputsOf(t).single.bytes);
    expect(tx, hasLength(2));
    expect(tx[1], 'F page 2'); // untouched page keeps its text
  });

  testWidgets('Passport photo: guides placed by hand, US output', (t) async {
    phone(t);
    // Plain light background, head roughly where the default guides sit.
    final im = img.Image(width: 1200, height: 1600);
    img.fill(im, color: img.ColorRgb8(236, 236, 236));
    img.fillCircle(im,
        x: 600, y: 650, radius: 300, color: img.ColorRgb8(170, 120, 95));
    final photo = Uint8List.fromList(img.encodeJpg(im, quality: 92));
    await t.pumpWidget(
        app(IdPhotoScreen(initialPhoto: PickedFile(photo, 'me.jpg'))));
    await pumpUntilFound(t, find.text('Line up your head'));
    expect(find.textContaining('inside the official'), findsOneWidget);
    await tapAndWait(
        t, find.text('Make photos'), find.byType(ToolOutputScreen));
    final outs = outputsOf(t);
    expect(outs.map((o) => o.name),
        ['us_passport_photo.jpg', 'us_passport_print_6x4in.jpg']);
    expect(ComplianceChecker.jpegDimensions(outs[0].bytes), (600, 600));
    expect(ComplianceChecker.jpegDimensions(outs[1].bytes), (1800, 1200));
    expect(find.textContaining('fam.state.gov'), findsOneWidget);
  });

  test('headFromFaceBox puts the head top above the face box', () {
    final h = headFromFaceBox(left: 100, top: 200, width: 200, height: 260);
    expect(h.chinY, 460);
    expect(h.topY, lessThan(200));
    expect(h.centerX, 200);
    final withContour = headFromFaceBox(
        left: 100, top: 200, width: 200, height: 260, contourTop: 180);
    expect(withContour.topY, lessThan(180));
    expect(headFromFaceBox(left: 0, top: 5, width: 10, height: 100).topY,
        greaterThanOrEqualTo(0));
  });

  testWidgets('Output screen: Save and Share never ask for an ad', (t) async {
    phone(t);
    final pdf = await textPdf('X', 1);
    // A free user: any ad already played before the file was made.
    await t.pumpWidget(app(
        ToolOutputScreen(
            title: 'Done',
            summary: 'Ready',
            outputs: [ToolOutput('x.pdf', pdf, 'application/pdf')]),
        pro: false));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Watch ad'), findsNothing);
    await t.tap(find.text('Share'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Watch ad'), findsNothing);
    expect(ads.rewardedShown, 0);
  });

  testWidgets('Output screen: saving works offline, with no ad', (t) async {
    phone(t);
    await t.pumpWidget(ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        adServiceProvider.overrideWithValue(ads),
        connectivityCheckProvider.overrideWithValue(() async => false),
      ],
      child: MaterialApp(
          home: ToolOutputScreen(
              title: 'Done',
              summary: 'Ready',
              outputs: [ToolOutput('a.jpg', jpeg(10, 10), 'image/jpeg')])),
    ));
    await t.pump();
    await t.tap(find.text('Save to Gallery'));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('You are offline'), findsNothing);
    expect(find.text('Watch ad'), findsNothing);
    expect(ads.rewardedShown, 0);
  });

  testWidgets('Stamp renderer makes real transparent PNGs', (t) async {
    phone(t);
    final r = (await t.runAsync(() async => (
          await StampRenderer.text('Jane Doe'),
          await StampRenderer.check(),
          await StampRenderer.signature([
            [const Offset(0, 0), const Offset(50, 20), const Offset(100, 5)]
          ]),
          await StampRenderer.signature([
            [const Offset(3, 3)]
          ]),
        )))!;
    final txt = img.decodePng(r.$1.png)!;
    expect(txt.numChannels, 4);
    expect(txt.getPixel(0, 0).a, 0); // transparent corner
    expect(r.$2.width, 96);
    expect(r.$3, isNotNull);
    expect(r.$3!.aspect, greaterThan(1)); // wide signature
    expect(r.$4, isNull); // a single dot is not a signature
  });

  test('file sizes read naturally, including tiny files', () {
    expect(formatBytes(41), '41 bytes');
    expect(formatBytes(2048), '2.0 KB');
    expect(formatBytes(3 * 1024 * 1024), '3.0 MB');
  });

  test('dates follow the locale', () {
    final d = DateTime(2026, 3, 7);
    expect(StampRenderer.today(const Locale('en', 'US'), d), '03/07/2026');
    expect(StampRenderer.today(const Locale('en', 'GB'), d), '07/03/2026');
    expect(StampRenderer.today(const Locale('en', 'IN'), d), '07/03/2026');
  });

  test('default page size: Letter in North America, A4 elsewhere', () {
    expect(defaultPageSize(const Locale('en', 'US')).label, 'US Letter');
    expect(defaultPageSize(const Locale('fr', 'CA')).label, 'US Letter');
    expect(defaultPageSize(const Locale('en', 'GB')).label, 'A4');
    expect(defaultPageSize(const Locale('hi', 'IN')).label, 'A4');
  });

  test('placed stamp height follows its shape on the page', () {
    final stamp = StampImage(Uint8List(0), 200, 100);
    final s = PlacedStamp(0, stamp, width: 0.4);
    // 0.4 of a 612-wide page = 244.8 pt wide; 2:1 stamp -> 122.4 pt high;
    // on a 792-high page that is 0.1545.
    expect(s.heightFor(612 / 792), closeTo(0.1545, 0.001));
  });

  group('Accessibility', () {
    Future<Map<String, Widget>> screens() async {
      final pdf = await textPdf('A', 2);
      return {
        'Tools': const ToolsScreen(),
        'Merge': MergePdfScreen(initialFiles: [
          PickedFile(pdf, 'a.pdf'),
          PickedFile(pdf, 'b.pdf'),
        ]),
        'Split': SplitPdfScreen(initialFile: PickedFile(pdf, 'a.pdf')),
        'Organise': OrganizePdfScreen(initialFile: PickedFile(pdf, 'a.pdf')),
        'PDF to images':
            PdfToImagesScreen(initialFile: PickedFile(pdf, 'a.pdf')),
        'Images to PDF': ImagesToPdfScreen(
            initialImages: [PickedFile(jpeg(300, 400), 'a.jpg')]),
        'Convert': ConvertImageScreen(
            initialFiles: [PickedFile(jpeg(300, 400), 'a.jpg')]),
        'Fill & sign': FillSignScreen(initialFile: PickedFile(pdf, 'a.pdf')),
        'Passport': const IdPhotoScreen(),
        'Output': ToolOutputScreen(
            title: 'Done',
            summary: 'Ready',
            outputs: [ToolOutput('a.jpg', jpeg(60, 80), 'image/jpeg')]),
      };
    }

    testWidgets('guidelines pass on every tool screen', (t) async {
      phone(t);
      final all = await screens();
      for (final entry in all.entries) {
        final handle = t.ensureSemantics();
        await t.pumpWidget(app(entry.value));
        await t.pump();
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 600)));
        await t.pump();
        await expectLater(t, meetsGuideline(androidTapTargetGuideline),
            reason: entry.key);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline),
            reason: entry.key);
        await expectLater(t, meetsGuideline(textContrastGuideline),
            reason: entry.key);
        handle.dispose();
      }
    });

    testWidgets('every tool screen lays out at 200 % text', (t) async {
      phone(t);
      final all = await screens();
      for (final entry in all.entries) {
        await t.pumpWidget(ProviderScope(
          overrides: [
            documentRepositoryProvider.overrideWithValue(DocumentRepository()),
            adServiceProvider.overrideWithValue(ads),
            connectivityCheckProvider.overrideWithValue(() async => true),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!),
            home: entry.value,
          ),
        ));
        await t.pump();
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 600)));
        await t.pump();
        expect(t.takeException(), isNull, reason: entry.key);
      }
    });
  });
}
