import 'dart:math' as math;

import 'package:document_shrinking/core/ads/ad_banner.dart';
import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/billing/billing_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/pdf_compressor.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/core/providers.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/home_search/custom_preset_dialog.dart';
import 'package:document_shrinking/features/pro/pro_screen.dart';
import 'package:document_shrinking/features/tools/fill_sign_screen.dart';
import 'package:document_shrinking/features/tools/ocr_screen.dart';
import 'package:document_shrinking/features/tools/redact_pdf_screen.dart';
import 'package:document_shrinking/features/tools/tools_screen.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/main.dart' show buildAppTheme;
import 'package:document_shrinking/models/document_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

Future<Uint8List> _simplePdf({
  String text = 'SnapSpec test',
  int pages = 1,
}) async {
  final d = pw.Document(version: pdfw.PdfVersion.pdf_1_4);
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(
      pageFormat: pdfw.PdfPageFormat.a4,
      build: (_) => pw.Center(
        child:
            pw.Text('$text ${i + 1}', style: const pw.TextStyle(fontSize: 22)),
      ),
    ));
  }
  return d.save();
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 60; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Uint8List _noisyJpg(int w, int h) {
  final im = img.Image(width: w, height: h);
  final rng = math.Random(7);
  for (var y = 0; y < h; y += 2) {
    for (var x = 0; x < w; x += 2) {
      final v = rng.nextInt(256);
      im.setPixelRgb(x, y, v, v, v);
      if (x + 1 < w) im.setPixelRgb(x + 1, y, v, v, v);
      if (y + 1 < h) im.setPixelRgb(x, y + 1, v, v, v);
      if (x + 1 < w && y + 1 < h) im.setPixelRgb(x + 1, y + 1, v, v, v);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 92));
}

Uint8List _tinyPng() {
  final im = img.Image(width: 80, height: 100);
  img.fill(im, color: img.ColorRgb8(255, 255, 255));
  return Uint8List.fromList(img.encodePng(im));
}

class _FailingBuyBilling implements BillingService {
  @override
  Future<List<ProPlan>> plans() async => const [
        ProPlan(
          basePlanId: 'monthly',
          price: '₹99',
          priceMicros: 99000000,
          currencyCode: 'INR',
          period: 'P1M',
          autoRenews: true,
          highlight: true,
        ),
      ];

  @override
  Future<bool> buy(ProPlan plan) async => false;

  @override
  Future<bool?> hasActivePro() async => false;

  @override
  Future<bool?> restore() async => false;

  @override
  Stream<PurchaseUpdate> get updates => const Stream.empty();

  @override
  void dispose() {}
}

class _SpyAdService extends NoAdService {
  int clearCalls = 0;

  @override
  void clearAppOpenSuppression() {
    clearCalls++;
    super.clearAppOpenSuppression();
  }
}

Widget _wrap(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: [
      documentRepositoryProvider.overrideWithValue(DocumentRepository()),
      connectivityCheckProvider.overrideWithValue(() async => true),
      adServiceProvider.overrideWithValue(NoAdService()),
      isProProvider.overrideWithValue(false),
      ...overrides,
    ],
    child: MaterialApp(
      theme: buildAppTheme(highContrast: false),
      home: child,
    ),
  );
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  group('P0 #1 & P2 #11: Ad slot stability and Tools copy', () {
    testWidgets('ToolsScreen disables collapsible banner and mentions JPG/PNG',
        (tester) async {
      await tester.pumpWidget(_wrap(const ToolsScreen(isActive: true)));
      await tester.pumpAndSettle();

      final slot = tester.widget<AdBannerSlot>(find.byType(AdBannerSlot));
      expect(slot.collapsible, isFalse);
      expect(slot.placement, BannerPlacement.anchored);
      expect(find.text('Each page as a JPG or PNG'), findsOneWidget);
    });

    testWidgets('HomeShell does not wrap IndexedStack in Opacity or Transform',
        (tester) async {
      await tester.pumpWidget(_wrap(const HomeShell()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final stackFinder = find.byType(IndexedStack);
      expect(stackFinder, findsOneWidget);
      final opacityAncestors = find.ancestor(
        of: stackFinder,
        matching: find.byType(Opacity),
      );
      expect(opacityAncestors, findsNothing);
    });
  });

  group('P1 #2: PdfCompressor.padPdf exact byte length', () {
    test('hits exact target bytes across digit boundaries without overshoot',
        () async {
      final base = await _simplePdf();
      for (final target in [
        base.length + 500,
        10000,
        51200,
        99999,
        100000,
        102400,
      ]) {
        final padded = PdfCompressor.padPdf(base, target);
        expect(padded, isNotNull, reason: 'target=$target');
        expect(padded!.length, equals(target), reason: 'target=$target');
        final count = await PdfTools.pageCount(padded);
        expect(count, 1, reason: 'padded PDF must remain valid at $target');
      }
    });

    test('PdfShrinker hits exact 100-100 KB window', () async {
      final res = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
        pageImagesBytes: [_noisyJpg(800, 1000)],
        minKb: 100,
        maxKb: 100,
        targetDpi: 150,
      ));
      expect(res.pdfBytes.lengthInBytes, equals(100 * 1024));
      expect(res.paddedBytesCount, greaterThan(0));
    });
  });

  group('P1 #6: PdfShrinker preserves requested page format', () {
    test('US Letter stays 612 x 792 pt when shrunk under a KB cap', () async {
      final res = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
        pageImagesBytes: [_noisyJpg(1000, 1300)],
        minKb: 1,
        maxKb: 120,
        targetDpi: 150,
        pageFormat: pdfw.PdfPageFormat.letter,
      ));
      final sizes = await PdfTools.pageSizes(res.pdfBytes);
      expect(sizes.single.width, closeTo(612.0, 1.0));
      expect(sizes.single.height, closeTo(792.0, 1.0));
    });

    test('fitImageToPage preserves landscape image aspect ratio', () async {
      final res = await PdfShrinker.shrinkPagesToPdf(PdfShrinkRequest(
        pageImagesBytes: [_noisyJpg(1200, 600)],
        minKb: 1,
        maxKb: 120,
        targetDpi: 150,
        fitImageToPage: true,
      ));
      final sizes = await PdfTools.pageSizes(res.pdfBytes);
      final aspect = sizes.single.width / sizes.single.height;
      expect(aspect, closeTo(2.0, 0.05));
    });
  });

  group('P2 #7: Vault hides 0x0 px and 0 DPI metadata', () {
    testWidgets('omits zero dims/DPI on tool output image record',
        (tester) async {
      final repo = DocumentRepository();
      final doc = DocumentRecord(
        documentId: 'd1',
        title: 'Converted photo',
        sourceMimeType: 'image/png',
        originalLocalUri: 'converted.png',
        originalSizeBytes: 2048,
        sha256Checksum: 'abc',
        createdAt: DateTime(2026, 12, 1),
      );
      final ver = DocumentVersion(
        versionId: 'v1',
        documentId: 'd1',
        presetId: 'tool_output',
        versionNumber: 1,
        outputLocalUri: 'missing.png',
        outputMimeType: 'image/png',
        outputSizeBytes: 2048,
        targetMinKb: 0,
        targetMaxKb: 2,
        outputWidthPx: 0,
        outputHeightPx: 0,
        outputDpi: 0,
        jpegQualityApplied: 90,
        paddingBytesAdded: 0,
        whiteBgFilterApplied: false,
        complianceStatus: 'PASSED',
        processingDurationMs: 10,
        createdAt: DateTime(2026, 12, 1),
        exportUnlocked: true,
      );
      await repo.saveDocumentVersion(doc, ver, outputBytes: _tinyPng());
      await tester.pumpWidget(_wrap(
        const VaultHistoryScreen(),
        overrides: [documentRepositoryProvider.overrideWithValue(repo)],
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('0×0 px'), findsNothing);
      expect(find.textContaining('0 DPI'), findsNothing);
      expect(find.textContaining('2.0 KB'), findsOneWidget);
    });
  });

  group('P2 #8 & #9: OcrScreen live Latin-1 warning and 48 dp remove target',
      () {
    testWidgets('warning updates live in Edit mode and close target >= 48 dp',
        (tester) async {
      await tester.pumpWidget(_wrap(
        OcrScreen(
          initialImages: [PickedFile(_tinyPng(), 'p.png')],
          recognizer: (_) async =>
              [const OcrLine('Hello नमस्ते', 10, 10, 80, 20)],
        ),
        overrides: [isProProvider.overrideWithValue(true)],
      ));
      await _pumpUntilFound(tester, find.textContaining("aren't Latin-1"));
      final removeSize = tester.getSize(find.bySemanticsLabel('Remove page 1'));
      expect(removeSize.width, greaterThanOrEqualTo(48));
      expect(removeSize.height, greaterThanOrEqualTo(48));

      await tester.ensureVisible(find.text('Edit text'));
      await tester.tap(find.text('Edit text'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Hello world');
      await tester.pump();
      expect(find.textContaining("aren't Latin-1"), findsNothing);

      await tester.enterText(find.byType(TextField), 'नमस्ते');
      await tester.pump();
      expect(find.textContaining("aren't Latin-1"), findsOneWidget);
    });
  });

  group('P2 #10: ProScreen clears App Open suppression when buy() fails', () {
    testWidgets('clearAppOpenSuppression called when buy returns false',
        (tester) async {
      final spy = _SpyAdService();
      await tester.pumpWidget(_wrap(
        const ProScreen(),
        overrides: [
          adServiceProvider.overrideWithValue(spy),
          billingServiceProvider.overrideWithValue(_FailingBuyBilling()),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Get Monthly for'));
      await tester.pumpAndSettle();

      expect(spy.appOpenSuppressions, equals(0));
      expect(spy.clearCalls, equals(1));
    });
  });

  group('P2 #13 & #17: Redact bounds clamp and CustomPresetDialog PDF fields',
      () {
    testWidgets('RedactPdfScreen.addBox clamps out-of-bounds drags',
        (tester) async {
      final pdf = await _simplePdf();
      final key = GlobalKey<State<RedactPdfScreen>>();
      await tester.pumpWidget(_wrap(
        RedactPdfScreen(key: key, initialFile: PickedFile(pdf, 'r.pdf')),
      ));
      await _pumpUntilFound(tester, find.byType(Image));

      final state = key.currentState! as dynamic;
      state.addBox(const Offset(-0.2, -0.3), const Offset(0.5, 0.4));
      await tester.pump();

      final mark = find.byKey(const ValueKey('redact-mark-0'));
      expect(mark, findsOneWidget);
      final canvasRect = tester.getRect(find.byType(Image));
      final blackBoxFinder = find.descendant(
        of: mark,
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.color == Colors.black,
        ),
      );
      if (blackBoxFinder.evaluate().isNotEmpty) {
        final rect = tester.getRect(blackBoxFinder.first);
        expect(rect.left, greaterThanOrEqualTo(canvasRect.left - 0.5));
        expect(rect.top, greaterThanOrEqualTo(canvasRect.top - 0.5));
        expect(rect.right, lessThanOrEqualTo(canvasRect.right + 0.5));
        expect(rect.bottom, lessThanOrEqualTo(canvasRect.bottom + 0.5));
      } else {
        final markRect = tester.getRect(mark);
        expect(markRect.left, greaterThanOrEqualTo(canvasRect.left - 0.5));
        expect(markRect.top, greaterThanOrEqualTo(canvasRect.top - 0.5));
      }
    });

    testWidgets('FillSignScreen clears redo stack when switching PDFs',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final twoPage = await _simplePdf(text: 'Page', pages: 2);
      final onePage = await _simplePdf(text: 'Single', pages: 1);
      final key = GlobalKey<State<FillSignScreen>>();
      await tester.pumpWidget(_wrap(
        FillSignScreen(key: key, initialFile: PickedFile(twoPage, 'two.pdf')),
      ));
      await _pumpUntilFound(tester, find.byType(Image));

      await tester.scrollUntilVisible(find.byTooltip('Next page'), 200);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Tick'), -200);
      await tester.tap(find.text('Tick'));
      await _pumpUntilFound(tester, find.text('1 item placed'));
      await tester.ensureVisible(find.byTooltip('Undo stamp'));
      await tester.tap(find.byTooltip('Undo stamp'));
      await tester.pump();
      expect(find.byTooltip('Redo stamp'), findsOneWidget);

      final state = key.currentState! as dynamic;
      await tester
          .runAsync(() => state.loadForTest([PickedFile(onePage, 'one.pdf')]));
      await tester.scrollUntilVisible(find.text('Page 1 of 1'), 200);
      expect(find.byTooltip('Redo stamp'), findsNothing);
    });

    testWidgets('CustomPresetDialog hides px/DPI fields for PDF format',
        (tester) async {
      await tester
          .pumpWidget(_wrap(const Scaffold(body: CustomPresetDialog())));
      await tester.pumpAndSettle();

      expect(find.text('Width'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('PDF').last);
      await tester.pumpAndSettle();

      expect(find.text('Width'), findsNothing);
      expect(find.text('Height'), findsNothing);
      expect(find.text('DPI'), findsNothing);
    });
  });
}
