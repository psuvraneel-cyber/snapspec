import 'dart:io';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/app_info.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/core/providers.dart';
import 'package:document_shrinking/core/share_intake.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/quick_tools/quick_tool_screen.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/tools/ocr_screen.dart';
import 'package:document_shrinking/features/tools/tool_output_screen.dart';
import 'package:document_shrinking/features/tools/widgets/next_step_strip.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/main.dart' show buildAppTheme;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

Future<Uint8List> _textPdf(String line) async {
  final d = pw.Document();
  d.addPage(pw.Page(
    pageFormat: pdfw.PdfPageFormat.a4,
    build: (_) => pw.Text(line, style: const pw.TextStyle(fontSize: 22)),
  ));
  return d.save();
}

Uint8List _sampleJpg() {
  final im = img.Image(width: 240, height: 320);
  img.fill(im, color: img.ColorRgb8(245, 245, 245));
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

Future<List<String>> _extractTexts(Uint8List pdf) async {
  final doc = await PdfDocument.openCustom(
    read: (buf, pos, size) {
      final n =
          (pos + size > pdf.length ? pdf.length - pos : size).clamp(0, size);
      for (var i = 0; i < n; i++) {
        buf[i] = pdf[pos + i];
      }
      return n;
    },
    fileSize: pdf.length,
    sourceName: 'verify.pdf',
    maxSizeToCacheOnMemory: pdf.length,
  );
  try {
    return [
      for (final p in doc.pages)
        ((await p.loadText())?.fullText ?? '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim(),
    ];
  } finally {
    await doc.dispose();
  }
}

class _SpyAdService extends NoAdService {
  int clearCalls = 0;

  @override
  void clearAppOpenSuppression() {
    clearCalls++;
    super.clearAppOpenSuppression();
  }
}

Widget _wrap(
  Widget child, {
  List<Override> overrides = const [],
  bool disableAnimations = false,
}) {
  return ProviderScope(
    overrides: [
      documentRepositoryProvider.overrideWithValue(DocumentRepository()),
      connectivityCheckProvider.overrideWithValue(() async => true),
      adServiceProvider.overrideWithValue(NoAdService()),
      ...overrides,
    ],
    child: MaterialApp(
      theme: buildAppTheme(highContrast: false),
      builder: (_, c) => MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          disableAnimations: disableAnimations,
        ),
        child: c!,
      ),
      home: child,
    ),
  );
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  group('Defect #1 & #8: PDF-to-OCR chaining and OCR edits', () {
    testWidgets('NextStepStrip hides Extract text on Searchable PDF',
        (tester) async {
      final pdf = await _textPdf('Already searchable');
      await tester.pumpWidget(_wrap(
        Scaffold(
          body: NextStepStrip(
            currentTitle: 'Searchable PDF',
            outputs: [ToolOutput('searchable.pdf', pdf, 'application/pdf')],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Extract text'), findsNothing);
    });

    testWidgets(
        'NextStepStrip chains PDF to OcrScreen using initialPdf without JPEG error',
        (tester) async {
      final pdf = await _textPdf('Invoice #42');
      await tester.pumpWidget(_wrap(
        Scaffold(
          body: NextStepStrip(
            currentTitle: 'Scanned PDF',
            outputs: [ToolOutput('scan.pdf', pdf, 'application/pdf')],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Extract text'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final screen = tester.widget<OcrScreen>(find.byType(OcrScreen));
      expect(screen.initialPdf, isNotNull);
      expect(screen.initialImages, isEmpty);
    });

    testWidgets('Corrupt PDF handed to OcrScreen does not burn a rewarded ad',
        (tester) async {
      final ads = NoAdService(outcome: RewardOutcome.earned);
      final corrupt = Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0]);
      await tester.pumpWidget(_wrap(
        OcrScreen(
          initialPdf: PickedFile(corrupt, 'broken.pdf'),
          recognizer: (_) async => const [],
        ),
        overrides: [adServiceProvider.overrideWithValue(ads)],
      ));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ads.rewardedShown, 0);
      expect(find.textContaining('damaged or incomplete'), findsOneWidget);
    });

    testWidgets('Edited OCR text updates searchable PDF text layer and copy',
        (tester) async {
      final jpg = _sampleJpg();
      await tester.pumpWidget(_wrap(
        OcrScreen(
          initialImages: [PickedFile(jpg, 'note.jpg')],
          recognizer: (_) async => const [
            OcrLine('Original typ0', 20, 40, 200, 30),
            OcrLine('नमस्ते', 20, 90, 120, 30),
          ],
        ),
        overrides: [isProProvider.overrideWithValue(true)],
      ));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
        if (find.text('Edit text').evaluate().isNotEmpty) break;
      }
      expect(
        find.textContaining('Use Copy text below, or tap Make searchable PDF'),
        findsOneWidget,
      );
      await tester.tap(find.text('Edit text'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField), 'Corrected text\nSecond line');
      await tester.tap(find.text('Done edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make searchable PDF'));
      for (var i = 0; i < 50; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 80));
        if (find.byType(ToolOutputScreen).evaluate().isNotEmpty) break;
      }
      final outScreen =
          tester.widget<ToolOutputScreen>(find.byType(ToolOutputScreen));
      final pdfBytes = outScreen.outputs.first.bytes;
      final txtBytes = outScreen.outputs[1].bytes;
      expect(String.fromCharCodes(txtBytes), contains('Corrected text'));
      final extracted = (await tester.runAsync(() => _extractTexts(pdfBytes)))!;
      expect(extracted.first, contains('Corrected text'));
      expect(extracted.first, isNot(contains('Original typ0')));
    });
  });

  group('Defect #2: Clean bevel-free splash assets', () {
    test('splash_art.png and splash_icon.png have transparent outer corners',
        () {
      for (final path in [
        'assets/icon/splash_art.png',
        'android/app/src/main/res/drawable-mdpi/splash_icon.png',
        'android/app/src/main/res/drawable-hdpi/splash_icon.png',
        'android/app/src/main/res/drawable-xhdpi/splash_icon.png',
        'android/app/src/main/res/drawable-xxhdpi/splash_icon.png',
        'android/app/src/main/res/drawable-xxxhdpi/splash_icon.png',
      ]) {
        final im = img.decodePng(File(path).readAsBytesSync());
        expect(im, isNotNull, reason: path);
        for (final (x, y) in [
          (0, 0),
          (im!.width - 1, 0),
          (0, im.height - 1),
          (im.width - 1, im.height - 1),
        ]) {
          expect(im.getPixel(x, y).a, 0, reason: '$path corner ($x,$y)');
        }
        // Center must be opaque icon artwork.
        expect(im.getPixel(im.width ~/ 2, im.height ~/ 2).a, 255, reason: path);
      }
    });
  });

  group('Defect #3, #6, #7: App Open suppression and Vault Gallery name', () {
    test('AdMobController.clearAppOpenSuppression clears pending flag', () {
      final caps = AdMobController();
      final t0 = DateTime(2026, 12, 26, 12, 0);
      caps.suppressNextAppOpen();
      caps.clearAppOpenSuppression();
      expect(
        caps.mayShowAppOpen(
          now: t0.add(const Duration(hours: 2)),
          backgroundedAt: t0.add(const Duration(hours: 1)),
          firstLaunch: false,
        ),
        isTrue,
      );
    });

    testWidgets('InternetGate clears suppression when resuming offline',
        (tester) async {
      final ads = _SpyAdService();
      await tester.pumpWidget(_wrap(
        const InternetGate(
          minBootTime: Duration.zero,
          child: Scaffold(body: Text('home')),
        ),
        overrides: [
          adServiceProvider.overrideWithValue(ads),
          connectivityCheckProvider.overrideWithValue(() async => false),
        ],
      ));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(ads.clearCalls, 1);
    });

    test(
        'external Intent launchers suppress App Open and Vault preview does not',
        () {
      expect(
        File('lib/features/tools/images_to_pdf_screen.dart').readAsStringSync(),
        contains('ToolPickers.scan(context: context, onError: _err)'),
      );
      expect(
        File('lib/features/tools/ocr_screen.dart').readAsStringSync(),
        contains('ToolPickers.scan(context: context, onError: _err)'),
      );
      final studio =
          File('lib/features/studio_editor/studio_editor_screen.dart')
              .readAsStringSync();
      expect('_suppressAppOpen();'.allMatches(studio).length,
          greaterThanOrEqualTo(3));
      final portal =
          File('lib/features/portal/portal_screen.dart').readAsStringSync();
      expect('_suppressAppOpen(context);'.allMatches(portal).length,
          greaterThanOrEqualTo(4));
      final specShare =
          File('lib/features/portal/spec_card_share.dart').readAsStringSync();
      expect(specShare, contains('.suppressNextAppOpen()'));

      final vault = File('lib/features/vault_history/vault_history_screen.dart')
          .readAsStringSync();
      expect(vault, contains("name: '\${safe}_snapspec'"));
      expect(vault, isNot(contains("name: '\${safe}_snapspec.\$ext'")));
      final viewStart = vault.indexOf('Future<void> _viewFile(');
      final viewEnd = vault.indexOf('Future<void> _renameItem(');
      expect(
        vault.substring(viewStart, viewEnd),
        isNot(contains('suppressNextAppOpen')),
      );
    });
  });

  group('Defect #4, #5, #9, #10: Version, phone nav, exact KB, output labels',
      () {
    test('kAppVersion matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match =
          RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec);
      expect(match?.group(1), kAppVersion);
    });

    testWidgets('SettingsScreen displays kAppVersionLabel', (tester) async {
      await tester.pumpWidget(_wrap(const SettingsScreen()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Version'), 300);
      expect(find.text(kAppVersionLabel), findsOneWidget);
    });

    testWidgets('HomeShell phone NavigationBar triggers tab crossfade',
        (tester) async {
      await tester
          .pumpWidget(_wrap(const HomeShell(), disableAnimations: false));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Tools'));
      await tester.pump();
      // With _selectTab active, animated transition starts mid-fade (< 1.0).
      final opacity = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .any((w) => w.opacity < 0.99);
      expect(opacity, isTrue);
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('QuickToolScreen allows minKb == maxKb and rejects min > max',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const QuickToolScreen(mode: QuickToolMode.photo)),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      // Reject min > max
      await tester.enterText(fields.at(0), '60');
      await tester.enterText(fields.at(1), '50');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Minimum KB cannot be larger than maximum KB'),
          findsOneWidget);

      // Accept min == max
      await tester.enterText(fields.at(0), '50');
      await tester.enterText(fields.at(1), '50');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(StudioEditorScreen), findsOneWidget);
    });

    testWidgets('ToolOutputScreen uses accurate Save button label',
        (tester) async {
      final pdf = await _textPdf('doc');
      await tester.pumpWidget(_wrap(ToolOutputScreen(
        title: 'Searchable PDF',
        summary: '1 page',
        outputs: [
          ToolOutput('a.pdf', pdf, 'application/pdf'),
          ToolOutput('a.txt', Uint8List.fromList([65]), 'text/plain'),
        ],
      )));
      await tester.pumpAndSettle();
      expect(find.text('Save files'), findsOneWidget);
    });

    test('ShareIntake.takeDroppedCount returns native count', () async {
      const ch = MethodChannel('snapspec/share');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'takeDroppedShareCount') return 2;
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, null));
      expect(await ShareIntake.takeDroppedCount(), 2);
    });

    test('SearchablePdf.plainText uses blank line between pages', () {
      final txt = SearchablePdf.plainText([
        OcrPage(Uint8List(0), const [OcrLine('A', 0, 0, 10, 10)]),
        OcrPage(Uint8List(0), const [OcrLine('B', 0, 0, 10, 10)]),
      ]);
      expect(txt, 'A\n\nB');
    });
  });
}
