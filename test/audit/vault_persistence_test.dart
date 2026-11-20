import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/database/vault_store.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:flutter_test/flutter_test.dart';

DocumentRecord _doc(String id) => DocumentRecord(
      documentId: id,
      title: 'SSC CGL - Photo',
      sourceMimeType: 'image/jpeg',
      originalLocalUri: 'photo.jpg',
      originalSizeBytes: 900000,
      sha256Checksum: 'abc',
      createdAt: DateTime(2026, 11, 17, 10, 30),
    );

DocumentVersion _ver(String id, String docId) => DocumentVersion(
      versionId: id,
      documentId: docId,
      presetId: 'ssc_cgl_photo',
      versionNumber: 1,
      outputLocalUri: 'pending',
      outputMimeType: 'image/jpeg',
      outputSizeBytes: 4,
      targetMinKb: 20,
      targetMaxKb: 50,
      outputWidthPx: 413,
      outputHeightPx: 531,
      outputDpi: 200,
      jpegQualityApplied: 80,
      paddingBytesAdded: 0,
      slateTextApplied: 'राहुल | 17-11-2026',
      whiteBgFilterApplied: false,
      complianceStatus: 'PASSED',
      processingDurationMs: 12,
      createdAt: DateTime(2026, 11, 17, 10, 30),
    );

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('vault_test_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  FileVaultStore store() => FileVaultStore(rootResolver: () async => root);

  test('VAULT-1: saved versions and files survive an app restart', () async {
    final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
    final first = DocumentRepository(store: store());
    await first.loadVault();
    final saved = await first.saveDocumentVersion(_doc('d1'), _ver('v1', 'd1'),
        outputBytes: bytes);
    expect(await File(saved.outputLocalUri).exists(), isTrue);

    // "Restart": brand-new repository + store over the same directory.
    final second = DocumentRepository(store: store());
    await second.loadVault();
    expect(second.allVersions, hasLength(1));
    final v = second.allVersions.single;
    expect(v.slateTextApplied, 'राहुल | 17-11-2026');
    expect(second.documentFor(v)?.title, 'SSC CGL - Photo');
    expect(await second.readOutput(v), bytes);
  });

  test('VAULT-2: delete removes the file and the index entry', () async {
    final repo = DocumentRepository(store: store());
    await repo.loadVault();
    final saved = await repo.saveDocumentVersion(_doc('d1'), _ver('v1', 'd1'),
        outputBytes: Uint8List.fromList([1, 2, 3, 4]));
    await repo.deleteVersion('v1');
    expect(await File(saved.outputLocalUri).exists(), isFalse);

    final reloaded = DocumentRepository(store: store());
    await reloaded.loadVault();
    expect(reloaded.allVersions, isEmpty);
  });

  test('VAULT-3: corrupt index does not crash, starts empty', () async {
    await File('${root.path}${Platform.pathSeparator}index.json')
        .writeAsString('{not json');
    final repo = DocumentRepository(store: store());
    await repo.loadVault();
    expect(repo.allVersions, isEmpty);
    // The failure is reported (not hidden) and the bad index is kept aside.
    expect(repo.vaultLoadError, isNotNull);
    expect(
        File('${root.path}${Platform.pathSeparator}index.json.corrupt')
            .existsSync(),
        isTrue);
    // Next launch starts cleanly.
    final next = DocumentRepository(store: store());
    await next.loadVault();
    expect(next.vaultLoadError, isNull);
  });

  test('VAULT-4: entries whose file was deleted externally are dropped',
      () async {
    final repo = DocumentRepository(store: store());
    await repo.loadVault();
    final saved = await repo.saveDocumentVersion(_doc('d1'), _ver('v1', 'd1'),
        outputBytes: Uint8List.fromList([1, 2, 3, 4]));
    await File(saved.outputLocalUri).delete();

    final reloaded = DocumentRepository(store: store());
    await reloaded.loadVault();
    expect(reloaded.allVersions, isEmpty);
  });
}
