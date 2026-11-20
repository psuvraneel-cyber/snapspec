import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/database/vault_store.dart';
import 'package:document_shrinking/core/providers.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/features/home_search/home_search_screen.dart';
import 'package:document_shrinking/features/portal/portal_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// In-memory Vault so the history screen has one real item.
class _MemoryStore implements VaultStore {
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

void main() {
  late DocumentRepository repo;
  final presetsJson =
      File('assets/presets/portal_specs_v1.json').readAsStringSync();
  final photo = img.Image(width: 600, height: 800);
  img.fill(photo, color: img.ColorRgb8(200, 180, 160));
  final photoJpg = Uint8List.fromList(img.encodeJpg(photo));

  setUp(() async {
    repo = DocumentRepository(store: _MemoryStore())
      ..seedPresetsFromJsonString(presetsJson);
    await repo.loadVault();
    await repo.saveDocumentVersion(
      DocumentRecord(
        documentId: 'd1',
        title: 'SSC CGL - Photograph',
        sourceMimeType: 'image/jpeg',
        originalLocalUri: 'photo.jpg',
        originalSizeBytes: 900000,
        sha256Checksum: 'abc',
        createdAt: DateTime(2026, 11, 17, 10, 30),
      ),
      DocumentVersion(
        versionId: 'v1',
        documentId: 'd1',
        presetId: 'ssc_cgl_photo',
        versionNumber: 1,
        outputLocalUri: 'pending',
        outputMimeType: 'image/jpeg',
        outputSizeBytes: photoJpg.length,
        targetMinKb: 20,
        targetMaxKb: 50,
        outputWidthPx: 413,
        outputHeightPx: 531,
        outputDpi: 200,
        jpegQualityApplied: 80,
        paddingBytesAdded: 0,
        whiteBgFilterApplied: false,
        complianceStatus: 'PASSED',
        processingDurationMs: 12,
        createdAt: DateTime(2026, 11, 17, 10, 30),
      ),
      outputBytes: photoJpg,
    );
  });

  Widget app(Widget home, {double textScale = 1.0}) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          themeModeProvider.overrideWith((ref) => ThemeMode.light),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      );

  final screens = <String, Widget Function(DocumentRepository)>{
    'Portal': (r) => PortalScreen(
        portalName: r.allPresets
            .firstWhere((p) => p.presetId == 'ssc_cgl_photo')
            .portalName),
    'Studio (photo with file)': (r) => StudioEditorScreen(
          preset: r.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo'),
          initialBytes: photoJpg,
          initialFileName: 'photo.jpg',
        ),
    'Result': (r) => VerificationReportScreen(
          preset: r.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo'),
          result: ShrinkResult(
            outputBytes: photoJpg,
            appliedQuality: 85,
            paddedBytesCount: 0,
            width: 413,
            height: 531,
            dpi: 200,
            durationMs: 1,
          ),
        ),
    'Vault (one item)': (r) => const VaultHistoryScreen(),
    'Search': (r) => const HomeSearchScreen(),
  };

  for (final entry in screens.entries) {
    testWidgets('A11Y ${entry.key}: tap targets, labels, contrast',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(entry.value(repo)));
      await tester.pump(const Duration(seconds: 2));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('A11Y ${entry.key}: lays out at 200% text size',
        (tester) async {
      await tester.pumpWidget(app(entry.value(repo), textScale: 2.0));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });
  }
}
