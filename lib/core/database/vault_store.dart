import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../models/document_models.dart';

/// What the vault index holds on disk.
class VaultSnapshot {
  final List<DocumentRecord> documents;
  final List<DocumentVersion> versions;

  const VaultSnapshot({required this.documents, required this.versions});

  static const empty = VaultSnapshot(documents: [], versions: []);
}

/// Persistence backend for the Verified Vault.
abstract class VaultStore {
  Future<VaultSnapshot> load();

  /// Writes the fitted output and returns its local URI (absolute path).
  Future<String> writeOutput(
      String versionId, String extension, Uint8List bytes);

  Future<Uint8List?> readOutput(String uri);

  Future<void> deleteOutput(String uri);

  Future<void> saveIndex(
    List<DocumentRecord> documents,
    List<DocumentVersion> versions,
  );
}

/// Stores fitted files under `<app documents>/vault/files/` and a JSON index
/// at `<app documents>/vault/index.json`. Everything stays on the device.
class FileVaultStore implements VaultStore {
  static const int indexSchemaVersion = 1;

  final Future<Directory> Function() _rootResolver;
  Directory? _root;
  Future<void> _saveQueue = Future.value();

  FileVaultStore({Future<Directory> Function()? rootResolver})
      : _rootResolver = rootResolver ?? _defaultRoot;

  static Future<Directory> _defaultRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}${Platform.pathSeparator}vault');
  }

  Future<Directory> _ensureRoot() async {
    final root = _root ??= await _rootResolver();
    final files = Directory(_join(root.path, 'files'));
    if (!await files.exists()) {
      await files.create(recursive: true);
    }
    return root;
  }

  static String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

  Future<File> _indexFile() async =>
      File(_join((await _ensureRoot()).path, 'index.json'));

  @override
  Future<VaultSnapshot> load() async {
    final file = await _indexFile();
    if (!await file.exists()) return VaultSnapshot.empty;
    try {
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final docs = (decoded['documents'] as List<dynamic>)
          .map((e) => DocumentRecord.fromJson(e as Map<String, dynamic>))
          .toList();
      final parsedVersions = [
        for (final e in decoded['versions'] as List<dynamic>)
          DocumentVersion.fromJson(e as Map<String, dynamic>),
      ];
      final exists = await Future.wait([
        for (final v in parsedVersions) File(v.outputLocalUri).exists(),
      ]);
      final versions = <DocumentVersion>[
        for (var i = 0; i < parsedVersions.length; i++)
          // Drop entries whose file was removed outside the app.
          if (exists[i]) parsedVersions[i],
      ];
      final liveDocIds = versions.map((v) => v.documentId).toSet();
      return VaultSnapshot(
        documents:
            docs.where((d) => liveDocIds.contains(d.documentId)).toList(),
        versions: versions,
      );
    } catch (e) {
      // Corrupt index: keep a copy for diagnosis so the next launch starts
      // fresh, then report the failure (the repository shows a message
      // instead of silently presenting an empty Vault).
      try {
        await file.rename('${file.path}.corrupt');
      } catch (_) {
        // The original error below is the one worth reporting.
      }
      throw FileSystemException('Vault index unreadable: $e', file.path);
    }
  }

  @override
  Future<String> writeOutput(
      String versionId, String extension, Uint8List bytes) async {
    final root = await _ensureRoot();
    final safeExt = extension.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final file = File(_join(_join(root.path, 'files'), '$versionId.$safeExt'));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<Uint8List?> readOutput(String uri) async {
    final file = File(uri);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> deleteOutput(String uri) async {
    final file = File(uri);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> saveIndex(
    List<DocumentRecord> documents,
    List<DocumentVersion> versions,
  ) {
    final docsCopy = List<DocumentRecord>.of(documents);
    final versionsCopy = List<DocumentVersion>.of(versions);
    return _saveQueue = _saveQueue.then(
      (_) => _writeIndex(docsCopy, versionsCopy),
      onError: (_) => _writeIndex(docsCopy, versionsCopy),
    );
  }

  Future<void> _writeIndex(
    List<DocumentRecord> documents,
    List<DocumentVersion> versions,
  ) async {
    final file = await _indexFile();
    final tmp = File('${file.path}.tmp');
    final payload = jsonEncode({
      'schema_version': indexSchemaVersion,
      'documents': documents.map((d) => d.toJson()).toList(),
      'versions': versions.map((v) => v.toJson()).toList(),
    });
    try {
      // Write-then-rename so a crash mid-write never corrupts the index.
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
