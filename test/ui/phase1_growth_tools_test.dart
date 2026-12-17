import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/providers.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/dpi_header_patcher.dart';
import 'package:document_shrinking/core/widgets/fullscreen_preview.dart';
import 'package:document_shrinking/core/widgets/pressable.dart';
import 'package:document_shrinking/core/widgets/skeleton.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/home/widgets/goal_picker_banner.dart';
import 'package:document_shrinking/features/home_search/custom_preset_dialog.dart';
import 'package:document_shrinking/features/portal/spec_card_share.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/tools/fill_sign_screen.dart';
import 'package:document_shrinking/features/tools/images_to_pdf_screen.dart';
import 'package:document_shrinking/features/tools/redact_pdf_screen.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/l10n/app_localizations.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/portal_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../helpers/pump.dart';

Future<Uint8List> _samplePdf() async {
  final d = pw.Document();
  d.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text('SnapSpec Test'))));
  return d.save();
}

Uint8List _sampleBmp(int width, int height) {
  final im = img.Image(width: width, height: height);
  img.fill(im, color: img.ColorRgb8(180, 190, 210));
  return Uint8List.fromList(img.encodeBmp(im));
}

Uint8List _sampleVp8xWebp(int width, int height) {
  final w = width - 1;
  final h = height - 1;
  final b = BytesBuilder();
  b.add('RIFF'.codeUnits);
  b.add([26, 0, 0, 0]);
  b.add('WEBP'.codeUnits);
  b.add('VP8X'.codeUnits);
  b.add([10, 0, 0, 0]);
  b.add([0, 0, 0, 0]);
  b.add([w & 0xFF, (w >> 8) & 0xFF, (w >> 16) & 0xFF]);
  b.add([h & 0xFF, (h >> 8) & 0xFF, (h >> 16) & 0xFF]);
  return b.toBytes();
}

Uint8List _sampleVp8lWebp(int width, int height) {
  final w = width - 1;
  final h = height - 1;
  final bits = (w & 0x3FFF) | ((h & 0x3FFF) << 14);
  final b = BytesBuilder();
  b.add('RIFF'.codeUnits);
  b.add([26, 0, 0, 0]);
  b.add('WEBP'.codeUnits);
  b.add('VP8L'.codeUnits);
  b.add([10, 0, 0, 0]);
  b.addByte(0x2F);
  b.add([
    bits & 0xFF,
    (bits >> 8) & 0xFF,
    (bits >> 16) & 0xFF,
    (bits >> 24) & 0xFF,
  ]);
  b.add([0, 0, 0, 0, 0]);
  return b.toBytes();
}

Uint8List _sampleVp8Webp(int width, int height) {
  final b = BytesBuilder();
  b.add('RIFF'.codeUnits);
  b.add([26, 0, 0, 0]);
  b.add('WEBP'.codeUnits);
  b.add('VP8 '.codeUnits);
  b.add([10, 0, 0, 0]);
  b.add([0, 0, 0]); // frame tag
  b.add([0x9D, 0x01, 0x2A]);
  b.add([width & 0xFF, (width >> 8) & 0x3F]);
  b.add([height & 0xFF, (height >> 8) & 0x3F]);
  return b.toBytes();
}

Uint8List _compliantPhotoJpg(int width, int height, int dpi) {
  final im = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      im.setPixelRgb(x, y, (x * 7 + y) % 256, (y * 11 + x) % 256, 160);
    }
  }
  final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 92));
  return DpiAndPaddingPatcher.patchJfifDpiHeader(jpg, dpi);
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  testWidgets(
      'GoalPickerBanner switches Hindi locale, picks goal, and respects Skip',
      (t) async {
    _phone(t);
    String? openedCategory;
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          settingsRestoredProvider.overrideWith((ref) => true),
          onboardingDoneProvider.overrideWith((ref) => false),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final locale = Locale(ref.watch(appLocaleCodeProvider));
            return MaterialApp(
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildAppTheme(highContrast: false),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Column(
                    children: [
                      Text(AppLocalizations.of(ctx)!.homeHeadline),
                      GoalPickerBanner(
                        onOpenCategory: (cat) => openedCategory = cat,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await t.pump();
    expect(find.text('What are you preparing today?'), findsOneWidget);
    expect(find.text('Private PDF & photo tools'), findsOneWidget);

    await t.tap(find.text('हिन्दी'));
    await t.pump();
    expect(find.text('निजी PDF और फ़ोटो टूल्स'), findsOneWidget);

    await t.tap(find.text('Exam form'));
    await t.pump();
    expect(openedCategory, 'Exams');
    expect(find.text('What are you preparing today?'), findsNothing);

    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          settingsRestoredProvider.overrideWith((ref) => true),
          onboardingDoneProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: Scaffold(
            body: GoalPickerBanner(onOpenCategory: (_) {}),
          ),
        ),
      ),
    );
    await t.pump();
    await t.tap(find.text('Skip'));
    await t.pump();
    expect(find.text('What are you preparing today?'), findsNothing);
  });

  test('SpecCardShare renders PNG and checklist summary', () async {
    const slot = PortalPreset(
      presetId: 'ssc_test_photo',
      category: 'Exams',
      portalName: 'SSC Exam Test',
      slotName: 'Passport Photo',
      docFormat: 'JPG',
      targetWidthPx: 413,
      targetHeightPx: 531,
      targetDpi: 200,
      minSizeKb: 20,
      maxSizeKb: 50,
      requiresNameDopSlate: true,
    );
    final summary = SpecCardShare.buildSummaryText('SSC Exam Test', [slot]);
    expect(summary, contains('SSC Exam Test'));
    expect(summary, contains('Passport Photo'));
    expect(summary, contains('20–50 KB'));
    expect(summary, contains('413×531 px'));
    expect(summary, contains(SpecCardShare.playStoreUrl));

    final png = await SpecCardShare.renderCardPng('SSC Exam Test', [slot]);
    expect(png.length, greaterThan(100));
    expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });

  testWidgets(
      'CustomPresetDialog creates preset and DocumentRepository persists it',
      (t) async {
    _phone(t);
    final repo = DocumentRepository();
    PortalPreset? created;
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(highContrast: false),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () async =>
                  created = await CustomPresetDialog.show(ctx),
              child: const Text('New spec'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('New spec'));
    await t.pumpAndSettle();

    expect(find.text('Create custom spec'), findsOneWidget);
    await t.enterText(
        find.widgetWithText(TextFormField, 'Form / Portal name'), 'SBI Clerk');
    await t.enterText(
        find.widgetWithText(TextFormField, 'Document name'), 'Thumbprint');
    await t.tap(find.text('Save spec'));
    await t.pumpAndSettle();

    expect(created, isNotNull);
    expect(created!.portalName, 'SBI Clerk');
    expect(created!.slotName, 'Thumbprint');
    expect(DocumentRepository.isCustomPreset(created!.presetId), isTrue);

    repo.upsertCustomPreset(created!);
    expect(repo.customPresets, hasLength(1));
    final exported = repo.exportCustomPresetsJson();
    final repo2 = DocumentRepository()..loadCustomPresetsFromJson(exported);
    expect(repo2.customPresets.single.portalName, 'SBI Clerk');
    expect(repo2.deleteCustomPreset(created!.presetId), isTrue);
    expect(repo2.customPresets, isEmpty);
  });

  testWidgets(
      'VerificationReportScreen shows rating nudge only when all checks pass and dismisses',
      (t) async {
    _phone(t);
    const preset = PortalPreset(
      presetId: 'test_ok_photo',
      category: 'Exams',
      portalName: 'Test Exam',
      slotName: 'Photo',
      docFormat: 'JPG',
      targetWidthPx: 413,
      targetHeightPx: 531,
      targetDpi: 200,
      minSizeKb: 20,
      maxSizeKb: 200,
    );
    final goodJpg = _compliantPhotoJpg(413, 531, 200);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          settingsRestoredProvider.overrideWith((ref) => true),
          ratingPromptDoneProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: VerificationReportScreen(
            preset: preset,
            result: ShrinkResult(
              outputBytes: goodJpg,
              appliedQuality: 92,
              paddedBytesCount: 0,
              width: 413,
              height: 531,
              dpi: 200,
              durationMs: 10,
            ),
            sourcePreviewBytes: goodJpg,
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Rate on Play Store'), findsOneWidget);

    await t.scrollUntilVisible(find.text('Not now'), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Not now'));
    await t.pump();
    expect(find.text('Rate on Play Store'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('ImagesToPdfScreen shows share note toggle only on free tier',
      (t) async {
    _phone(t);
    Widget buildScreen(bool pro) => ProviderScope(
          key: UniqueKey(),
          overrides: [
            documentRepositoryProvider.overrideWithValue(DocumentRepository()),
            adServiceProvider.overrideWithValue(NoAdService()),
            connectivityCheckProvider.overrideWithValue(() async => true),
            isProProvider.overrideWithValue(pro),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: const ImagesToPdfScreen(),
          ),
        );

    await t.pumpWidget(buildScreen(false));
    await t.pump();
    expect(find.text('Add SnapSpec share note'), findsOneWidget);

    await t.pumpWidget(buildScreen(true));
    await t.pump();
    expect(find.text('Add SnapSpec share note'), findsNothing);
  });

  testWidgets(
      'FullscreenPreviewDialog supports Split Before/After compare mode',
      (t) async {
    _phone(t);
    final imgA = _compliantPhotoJpg(120, 120, 200);
    final imgB = _compliantPhotoJpg(120, 120, 200);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(highContrast: false),
        home: FullscreenPreviewDialog(
          title: 'Compare test',
          bytes: imgB,
          beforeBytes: imgA,
        ),
      ),
    );
    await t.pump();
    expect(find.text('Split'), findsOneWidget);
    await t.tap(find.text('Split'));
    await t.pump();
    expect(find.text('Before'), findsAtLeastNWidgets(1));
    expect(find.text('After'), findsAtLeastNWidgets(1));
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'StudioEditorScreen parses WebP and BMP headers for low-res warning and shows PDF organiser',
      (t) async {
    _phone(t);
    expect(
      StudioEditorScreen.parseBmpOrWebpDims(_sampleBmp(40, 50)),
      (40, 50),
    );
    expect(
      StudioEditorScreen.parseBmpOrWebpDims(_sampleVp8xWebp(44, 52)),
      (44, 52),
    );
    expect(
      StudioEditorScreen.parseBmpOrWebpDims(_sampleVp8lWebp(64, 72)),
      (64, 72),
    );
    expect(
      StudioEditorScreen.parseBmpOrWebpDims(_sampleVp8Webp(88, 96)),
      (88, 96),
    );

    const photoPreset = PortalPreset(
      presetId: 'ssc_photo_test',
      category: 'Exams',
      portalName: 'SSC',
      slotName: 'Photo',
      docFormat: 'JPG',
      targetWidthPx: 413,
      targetHeightPx: 531,
      targetDpi: 200,
      minSizeKb: 20,
      maxSizeKb: 50,
    );
    final tinyBmp = _sampleBmp(40, 40);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: StudioEditorScreen(
            preset: photoPreset,
            initialBytes: tinyBmp,
            initialFileName: 'tiny.bmp',
          ),
        ),
      ),
    );
    await pumpUntilFound(t, find.textContaining('40×40 px'));
    expect(find.textContaining('40×40 px'), findsOneWidget);

    final pdfBytes = await t.runAsync(_samplePdf);
    const pdfPreset = PortalPreset(
      presetId: 'pdf_test',
      category: 'Exams',
      portalName: 'UPSC',
      slotName: 'Certificate PDF',
      docFormat: 'PDF',
      targetWidthPx: 0,
      targetHeightPx: 0,
      targetDpi: 150,
      minSizeKb: 10,
      maxSizeKb: 500,
    );
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: StudioEditorScreen(
            preset: pdfPreset,
            initialBytes: pdfBytes,
            initialFileName: 'cert.pdf',
          ),
        ),
      ),
    );
    await pumpUntilFound(t, find.byTooltip('Organise PDF pages'));
    expect(find.byTooltip('Organise PDF pages'), findsOneWidget);
  });

  testWidgets(
      'RedactPdfScreen exposes Undo/Redo mark actions and resize handle',
      (t) async {
    _phone(t);
    final sem = t.ensureSemantics();
    final pdf = await t.runAsync(_samplePdf);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          isProProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: RedactPdfScreen(
            initialFile: PickedFile(pdf!, 'doc.pdf'),
          ),
        ),
      ),
    );
    await pumpUntilFound(t, find.byType(Image));
    final r = t.getRect(find.byType(Image).first);
    await t.dragFrom(
        r.topLeft + const Offset(10, 10), Offset(r.width * 0.5, 40));
    await pumpUntilFound(t, find.byTooltip('Undo mark'));

    expect(find.byTooltip('Undo mark'), findsOneWidget);
    expect(find.byTooltip('Redo mark'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('redact-mark-0')));
    await t.pump();
    expect(find.bySemanticsLabel('Resize redaction mark'), findsOneWidget);

    await t.tap(find.byTooltip('Undo mark'));
    await t.pump();
    expect(find.byKey(const ValueKey('redact-mark-0')), findsNothing);

    await t.tap(find.byTooltip('Redo mark'));
    await t.pump();
    expect(find.byKey(const ValueKey('redact-mark-0')), findsOneWidget);
    sem.dispose();
  });

  testWidgets('FillSignScreen supports Draw ink mode and corner resize handle',
      (t) async {
    _phone(t);
    final sem = t.ensureSemantics();
    final pdf = await t.runAsync(_samplePdf);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          isProProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: FillSignScreen(
            initialFile: PickedFile(pdf!, 'form.pdf'),
          ),
        ),
      ),
    );
    await pumpUntilFound(t, find.text('Draw ink'));

    await t.tap(find.text('Draw ink'));
    await t.pump();
    expect(find.text('Pen'), findsOneWidget);
    expect(find.text('Highlight'), findsOneWidget);
    expect(find.text('Done ink'), findsOneWidget);
    await t.tap(find.text('Done ink'));
    await t.pump();

    await t.tap(find.text('Date'));
    await pumpUntilFound(t, find.bySemanticsLabel('Resize selected item'));
    expect(find.bySemanticsLabel('Resize selected item'), findsOneWidget);
    sem.dispose();
  });

  testWidgets(
      'Reduced motion keeps BootScreen, SkeletonBox, and Pressable safe',
      (t) async {
    _phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(highContrast: false),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Column(
              children: [
                const Expanded(child: BootScreen()),
                const SkeletonBox(width: 80, height: 16),
                Pressable(
                  child: GestureDetector(
                    onTap: () {},
                    child: const SizedBox(
                      width: 80,
                      height: 48,
                      child: Text('Tap'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Tap'));
    await t.pump(const Duration(milliseconds: 200));
    expect(t.takeException(), isNull);
  });
}
