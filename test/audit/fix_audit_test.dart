import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/database/vault_store.dart';
import 'package:document_shrinking/core/share_intake.dart';
import 'package:document_shrinking/core/utils/temp_files.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:document_shrinking/models/input_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Vault whose index can't be read.
class _BrokenStore implements VaultStore {
  @override
  Future<VaultSnapshot> load() async => throw const FileSystemException('bad');
  @override
  Future<String> writeOutput(String id, String ext, Uint8List bytes) async =>
      '';
  @override
  Future<Uint8List?> readOutput(String uri) async => null;
  @override
  Future<void> deleteOutput(String uri) async {}
  @override
  Future<void> saveIndex(
      List<DocumentRecord> documents, List<DocumentVersion> versions) async {}
}

void main() {
  test('FIX-B4: a broken Vault index is reported, not swallowed', () async {
    final repo = DocumentRepository(store: _BrokenStore());
    await repo.loadVault(); // must not throw
    expect(repo.vaultLoadError, isNotNull);
  });

  test('FIX-B5: ad services can be disposed', () {
    final ads = NoAdService();
    ads.dispose();
    expect(ads.disposed, isTrue);
  });

  group('FIX-J2: temporary files are cleaned up', () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync('snapspec_test');
      TempFiles.tempRoot = () async => root;
    });
    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('share files are purged before each new share', () async {
      final a = await TempFiles.writeForShare('a.jpg', [1, 2, 3]);
      expect(a.existsSync(), isTrue);
      final b = await TempFiles.writeForShare('b.jpg', [4, 5]);
      expect(a.existsSync(), isFalse);
      expect(b.existsSync(), isTrue);
      await TempFiles.purgeShareDir();
      expect(Directory('${root.path}/share').existsSync(), isFalse);
    });

    test('shared-in cache copies are deleted after reading', () async {
      final f = File('${root.path}/copy.jpg')..writeAsBytesSync([1]);
      await ShareIntake.deleteQuietly(f);
      expect(f.existsSync(), isFalse);
      // Deleting a missing file is harmless.
      await ShareIntake.deleteQuietly(f);
    });
  });

  testWidgets('FIX-G1: PDF uploads are capped at 60 MB in total',
      (tester) async {
    final repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
    final preset =
        repo.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_id_pdf');
    Uint8List jpegOf(int mb) {
      final b = Uint8List(mb * 1024 * 1024);
      b[0] = 0xFF;
      b[1] = 0xD8;
      b[2] = 0xFF;
      return b;
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(repo),
        adServiceProvider.overrideWithValue(NoAdService()),
        connectivityCheckProvider.overrideWithValue(() async => true),
      ],
      child: MaterialApp(
        home: StudioEditorScreen(
          preset: preset,
          initialFiles: [
            InputFile(jpegOf(24), 'a.jpg'),
            InputFile(jpegOf(24), 'b.jpg'),
            InputFile(jpegOf(24), 'c.jpg'), // 72 MB in total: rejected
          ],
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('Page 2'), findsOneWidget);
    expect(find.text('Page 3'), findsNothing);
    expect(find.textContaining('1 shared file was skipped'), findsOneWidget);
    expect(StudioEditorScreen.maxTotalBytes, 60 * 1024 * 1024);
  });
}
