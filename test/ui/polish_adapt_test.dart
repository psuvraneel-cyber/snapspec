import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/database/vault_store.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/widgets/fullscreen_preview.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/portal/portal_screen.dart';
import 'package:document_shrinking/features/quick_tools/quick_tool_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/tools/fill_sign_screen.dart';
import 'package:document_shrinking/features/tools/id_photo_screen.dart';
import 'package:document_shrinking/features/tools/redact_pdf_screen.dart';
import 'package:document_shrinking/features/tools/straighten_screen.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../helpers/pump.dart';

class _MemStore implements VaultStore {
  final _files = <String, Uint8List>{};
  @override
  Future<VaultSnapshot> load() async => VaultSnapshot.empty;
  @override
  Future<String> writeOutput(String id, String ext, Uint8List bytes) async {
    final uri = 'mem://$id.$ext';
    _files[uri] = bytes;
    return uri;
  }

  @override
  Future<Uint8List?> readOutput(String uri) async => _files[uri];
  @override
  Future<void> deleteOutput(String uri) async => _files.remove(uri);
  @override
  Future<void> saveIndex(
      List<DocumentRecord> documents, List<DocumentVersion> versions) async {}
}

Uint8List _jpg(int w, int h) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(220, 210, 200));
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

Future<Uint8List> _pdf(List<String> pages) {
  final doc = pw.Document();
  for (final p in pages) {
    doc.addPage(pw.Page(build: (_) => pw.Text(p)));
  }
  return doc.save();
}

void main() {
  late DocumentRepository repo;
  final presetsJson =
      File('assets/presets/portal_specs_v1.json').readAsStringSync();

  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  setUp(() async {
    repo = DocumentRepository(store: _MemStore())
      ..seedPresetsFromJsonString(presetsJson);
    await repo.loadVault();
  });

  Widget app(
    Widget home, {
    double textScale = 1.0,
    bool disableAnimations = false,
  }) =>
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQueryData.fromView(View.of(context)).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: ProviderScope(
            overrides: [
              documentRepositoryProvider.overrideWithValue(repo),
              adServiceProvider.overrideWithValue(NoAdService()),
              connectivityCheckProvider.overrideWithValue(() async => true),
              isProProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: buildAppTheme(highContrast: false),
              home: home,
            ),
          ),
        ),
      );

  testWidgets('Tablet width switches HomeShell to NavigationRail', (t) async {
    t.view.physicalSize = const Size(1024, 768);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const HomeShell()));
    await t.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await t.tap(find.text('Tools'));
    await t.pumpAndSettle();
    expect(find.text('Extract text (OCR)'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Ultra-narrow 320dp phone at 200% text scale lays out cleanly',
      (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const HomeShell(), textScale: 2.0));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await t.pumpWidget(app(
      const QuickToolScreen(key: ValueKey('qt-320'), mode: QuickToolMode.photo),
      textScale: 2.0,
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Landscape phone lays out Studio, Result, IdPhoto, Straighten',
      (t) async {
    t.view.physicalSize = const Size(840, 390);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final preset =
        repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
    final photo = _jpg(500, 600);

    await t.pumpWidget(app(StudioEditorScreen(
      key: const ValueKey('land-studio'),
      preset: preset,
      initialBytes: photo,
      initialFileName: 'me.jpg',
    )));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await t.pumpWidget(app(VerificationReportScreen(
      key: const ValueKey('land-result'),
      preset: preset,
      result: ShrinkResult(
        outputBytes: _jpg(413, 531),
        appliedQuality: 90,
        paddedBytesCount: 0,
        width: 413,
        height: 531,
        dpi: 200,
        durationMs: 2,
      ),
    )));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await t.pumpWidget(app(
      IdPhotoScreen(
          key: const ValueKey('land-id'),
          initialPhoto: PickedFile(photo, 'id.jpg')),
    ));
    await pumpUntilFound(t, find.text('Line up your head'));
    expect(t.takeException(), isNull);

    await t.pumpWidget(app(
      StraightenScreen(
          key: const ValueKey('land-str'),
          initialPhoto: PickedFile(photo, 'page.jpg')),
    ));
    await pumpUntilFound(t, find.text('Drag the corners to the page'));
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'Studio shows low-res warning, upload preview, and 4-corner cropper',
      (t) async {
    t.view.physicalSize = const Size(411, 914);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final preset =
        repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
    await t.pumpWidget(app(StudioEditorScreen(
      preset: preset,
      initialBytes: _jpg(120, 120),
      initialFileName: 'tiny.jpg',
    )));
    await t.pumpAndSettle();

    expect(find.textContaining('smaller than 413×531 px'), findsOneWidget);
    expect(find.textContaining('Tap to view'), findsOneWidget);

    await t.tap(find.text('tiny.jpg'));
    await t.pumpAndSettle();
    expect(find.byType(FullscreenPreviewDialog), findsOneWidget);
    await t.tap(find.byTooltip('Close preview'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Crop & rotate'));
    await pumpUntilFound(t, find.bySemanticsLabel('Top left crop corner'));
    expect(find.bySemanticsLabel('Top left crop corner'), findsOneWidget);
    expect(find.bySemanticsLabel('Top right crop corner'), findsOneWidget);
    expect(find.bySemanticsLabel('Bottom left crop corner'), findsOneWidget);
    expect(find.bySemanticsLabel('Bottom right crop corner'), findsOneWidget);
    expect(find.textContaining('px selected'), findsOneWidget);
  });

  testWidgets('Vault supports renaming and Portal shows Save + Fullscreen view',
      (t) async {
    t.view.physicalSize = const Size(411, 914);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final preset =
        repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
    final bytes = _jpg(413, 531);
    await repo.saveDocumentVersion(
      DocumentRecord(
        documentId: 'doc_1',
        title: 'Old Title',
        sourceMimeType: 'image/jpeg',
        originalLocalUri: 'a.jpg',
        originalSizeBytes: 5000,
        sha256Checksum: 'sum',
        createdAt: DateTime(2026, 12, 16),
      ),
      DocumentVersion(
        versionId: 'ver_1',
        documentId: 'doc_1',
        presetId: preset.presetId,
        versionNumber: 1,
        outputLocalUri: 'pending',
        outputMimeType: 'image/jpeg',
        outputSizeBytes: bytes.length,
        targetMinKb: preset.minSizeKb,
        targetMaxKb: preset.maxSizeKb,
        outputWidthPx: 413,
        outputHeightPx: 531,
        outputDpi: 200,
        jpegQualityApplied: 90,
        paddingBytesAdded: 0,
        whiteBgFilterApplied: false,
        complianceStatus: 'PASSED',
        processingDurationMs: 5,
        createdAt: DateTime(2026, 12, 16),
        exportUnlocked: true,
      ),
      outputBytes: bytes,
    );

    await t.pumpWidget(app(const VaultHistoryScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('Old Title'));
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'New Title');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('New Title'), findsOneWidget);

    await t.pumpWidget(app(PortalScreen(
      key: const ValueKey('portal-save'),
      portalName: preset.portalName,
    )));
    await t.pumpAndSettle();
    await t.tap(find.text(preset.slotName));
    await t.pumpAndSettle();
    expect(find.text('Save to Gallery'), findsOneWidget);
    await t.tap(find.text('View saved file'));
    await t.pumpAndSettle();
    expect(find.byType(FullscreenPreviewDialog), findsOneWidget);
  });

  testWidgets('Redact supports individual box removal and zoom toggle',
      (t) async {
    t.view.physicalSize = const Size(411, 914);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final src = await _pdf(['Sensitive 12345']);
    await t.pumpWidget(
        app(RedactPdfScreen(initialFile: PickedFile(src, 's.pdf'))));
    await pumpUntilFound(t, find.byType(Image));

    final imgFinder = find.byType(Image).first;
    final rect = t.getRect(imgFinder);
    await t.dragFrom(rect.topLeft + const Offset(20, 20), const Offset(80, 40));
    await t.pumpAndSettle();
    expect(find.textContaining('1 mark total'), findsOneWidget);

    // Tap the drawn black box to select it and remove just that box.
    final markFinder = find.byKey(const ValueKey('redact-mark-0'));
    await t.ensureVisible(markFinder);
    await t.pump();
    await t.tap(markFinder);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Remove selected mark'));
    expect(find.text('Remove selected mark'), findsOneWidget);
    await t.tap(find.text('Remove selected mark'));
    await t.pumpAndSettle();
    expect(find.textContaining('0 marks total'), findsOneWidget);

    await t.tap(find.text('Zoom'));
    await t.pumpAndSettle();
    expect(find.text('Done zoom'), findsOneWidget);
  });

  testWidgets('Fill & Sign delete is undoable via redo', (t) async {
    t.view.physicalSize = const Size(411, 914);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final src = await _pdf(['Form page 1']);
    await t
        .pumpWidget(app(FillSignScreen(initialFile: PickedFile(src, 'f.pdf'))));
    await pumpUntilFound(t, find.byType(Image));
    await pumpUntilFound(t, find.text('Tick'));

    await t.tap(find.text('Tick'));
    await pumpUntilFound(t, find.byTooltip('Delete selected item'));
    expect(find.textContaining('1 item'), findsWidgets);

    final delFinder = find.byTooltip('Delete selected item');
    await t.ensureVisible(delFinder);
    await t.pump();
    await t.tap(delFinder);
    await t.pumpAndSettle();
    expect(find.textContaining('0 items placed'), findsOneWidget);

    final redoFinder = find.byTooltip('Redo stamp');
    await t.ensureVisible(redoFinder);
    await t.pump();
    await t.tap(redoFinder);
    await t.pumpAndSettle();
    expect(find.textContaining('1 item placed'), findsOneWidget);
  });

  testWidgets('BootScreen honors disableAnimations', (t) async {
    await t.pumpWidget(app(const BootScreen(), disableAnimations: true));
    await t.pump();
    expect(find.text('SnapSpec'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
