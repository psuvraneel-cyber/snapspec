import 'dart:convert';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../models/portal_preset.dart';
import '../../models/portal_group.dart';
import '../../models/document_models.dart';
import 'vault_store.dart';

List<PortalPreset> _parsePresets(String rawJson) {
  final List<dynamic> decoded = jsonDecode(rawJson) as List<dynamic>;
  final seenIds = <String>{};
  final parsed = <PortalPreset>[];
  for (final item in decoded) {
    final preset = PortalPreset.fromJson(item as Map<String, dynamic>);
    if (seenIds.add(preset.presetId)) {
      parsed.add(preset);
    }
  }
  return parsed;
}

/// Local-first Repository managing PortalPresets, Documents, and Versions.
///
/// The Verified Vault is persisted through [VaultStore] (files + JSON index on
/// the device). Without a store (tests) everything stays in memory.
class DocumentRepository extends ChangeNotifier {
  DocumentRepository({VaultStore? store}) : _store = store;

  final VaultStore? _store;
  final Map<String, Uint8List> _memoryOutputs = {};
  bool _vaultLoaded = false;
  Future<void>? _loadFuture;
  bool get vaultLoaded => _vaultLoaded;

  final List<PortalPreset> _presets = [];
  final List<PortalPreset> _customPresets = [];
  final Map<String, PortalPreset> _presetsById = {};
  List<PortalGroup>? _groupedPortals;
  final List<DocumentRecord> _documents = [];
  final List<DocumentVersion> _versions = [];

  bool get isSeeded => _presets.isNotEmpty;
  List<PortalPreset> get allPresets => List.unmodifiable(_presets);
  List<PortalGroup> get groupedPortals =>
      _groupedPortals ??= List.unmodifiable(PortalGroup.fromPresets(_presets));
  List<DocumentVersion> get allVersions => List.unmodifiable(_versions);

  /// Seeds the 150+ verified portal presets from bundled JSON asset
  Future<int> seedPresetsFromAsset([
    String assetPath = 'assets/presets/portal_specs_v1.json',
  ]) async {
    final String rawJson = await rootBundle.loadString(assetPath);
    final parsed = await Isolate.run(() => _parsePresets(rawJson));
    return _setPresets(parsed);
  }

  int seedPresetsFromJsonString(String rawJson) =>
      _setPresets(_parsePresets(rawJson));

  int _setPresets(List<PortalPreset> parsed) {
    _presets
      ..clear()
      ..addAll(_customPresets)
      ..addAll(parsed.where((p) => !isCustomPreset(p.presetId)));
    _presetsById
      ..clear()
      ..addEntries(_presets.map((p) => MapEntry(p.presetId, p)));
    _groupedPortals = null;
    return _presets.length;
  }

  static bool isCustomPreset(String presetId) => presetId.startsWith('custom_');

  List<PortalPreset> get customPresets => List.unmodifiable(_customPresets);

  void upsertCustomPreset(PortalPreset preset) {
    final normalized = preset.presetId.startsWith('custom_')
        ? preset
        : PortalPreset(
            presetId: 'custom_${preset.presetId}',
            category: preset.category,
            portalName: preset.portalName,
            slotName: preset.slotName,
            docFormat: preset.docFormat,
            targetWidthPx: preset.targetWidthPx,
            targetHeightPx: preset.targetHeightPx,
            targetDpi: preset.targetDpi,
            minSizeKb: preset.minSizeKb,
            maxSizeKb: preset.maxSizeKb,
            requiresNameDopSlate: preset.requiresNameDopSlate,
            requiresWhiteBgClean: preset.requiresWhiteBgClean,
          );
    _customPresets.removeWhere((p) => p.presetId == normalized.presetId);
    _customPresets.insert(0, normalized);
    _presets.removeWhere((p) => p.presetId == normalized.presetId);
    _presets.insert(0, normalized);
    _presetsById[normalized.presetId] = normalized;
    _groupedPortals = null;
    notifyListeners();
  }

  bool deleteCustomPreset(String presetId) {
    if (!isCustomPreset(presetId)) return false;
    final removed = _customPresets.any((p) => p.presetId == presetId);
    _customPresets.removeWhere((p) => p.presetId == presetId);
    _presets.removeWhere((p) => p.presetId == presetId);
    _presetsById.remove(presetId);
    _groupedPortals = null;
    if (removed) notifyListeners();
    return removed;
  }

  void loadCustomPresetsFromJson(Object? raw) {
    if (raw is! List) return;
    final parsed = <PortalPreset>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        try {
          parsed.add(PortalPreset.fromJson(item));
        } catch (_) {}
      } else if (item is Map) {
        try {
          parsed.add(PortalPreset.fromJson(Map<String, dynamic>.from(item)));
        } catch (_) {}
      }
    }
    if (parsed.isEmpty) return;
    _customPresets
      ..clear()
      ..addAll(parsed);
    final existingIds = {for (final p in _customPresets) p.presetId};
    _presets.removeWhere((p) => existingIds.contains(p.presetId));
    _presets.insertAll(0, _customPresets);
    for (final p in _customPresets) {
      _presetsById[p.presetId] = p;
    }
    _groupedPortals = null;
    notifyListeners();
  }

  List<Map<String, dynamic>> exportCustomPresetsJson() =>
      [for (final p in _customPresets) p.toJson()];

  /// Fast case-insensitive search across portal name, slot name, and category
  List<PortalPreset> searchPresets({String query = '', String? category}) {
    final q = query.trim().toLowerCase();
    return _presets.where((p) {
      final matchesCategory =
          category == null || category == 'All' || p.category == category;
      if (!matchesCategory) return false;
      if (q.isEmpty) return true;
      return p.portalName.toLowerCase().contains(q) ||
          p.slotName.toLowerCase().contains(q) ||
          p.presetId.toLowerCase().contains(q);
    }).toList();
  }

  /// Loads the persisted vault once. Safe to call repeatedly.
  /// Set when the Vault index could not be read (the catalogue still works).
  String? vaultLoadError;

  /// True once the user has been told about [vaultLoadError] this run.
  bool vaultErrorShown = false;

  Future<void> loadVault() async {
    if (_vaultLoaded) return;
    if (_loadFuture != null) return _loadFuture!;
    final future = _loadFuture = _doLoadVault();
    try {
      await future;
    } finally {
      if (identical(_loadFuture, future)) _loadFuture = null;
    }
  }

  Future<void> _doLoadVault() async {
    final store = _store;
    if (store == null) {
      _vaultLoaded = true;
      return;
    }
    final VaultSnapshot snap;
    try {
      snap = await store.load();
    } catch (e) {
      vaultLoadError = '$e';
      _vaultLoaded = true;
      notifyListeners();
      return;
    }
    // Preserve any records saved concurrently while load() was in flight.
    final seenDocs = {for (final d in _documents) d.documentId};
    for (final d in snap.documents) {
      if (seenDocs.add(d.documentId)) _documents.add(d);
    }
    final seenVers = {for (final v in _versions) v.versionId};
    for (final v in snap.versions) {
      if (seenVers.add(v.versionId)) _versions.add(v);
    }
    _versions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _vaultLoaded = true;
    notifyListeners();
  }

  /// Saves [version] (and its fitted [outputBytes]) to the vault. Returns the
  /// stored version, whose `outputLocalUri` points at the saved file.
  Future<DocumentVersion> saveDocumentVersion(
    DocumentRecord doc,
    DocumentVersion version, {
    Uint8List? outputBytes,
  }) async {
    var stored = version;
    final store = _store;
    if (outputBytes != null) {
      if (store != null) {
        final ext = version.outputMimeType == 'application/pdf' ? 'pdf' : 'jpg';
        final uri =
            await store.writeOutput(version.versionId, ext, outputBytes);
        stored = version.copyWith(outputLocalUri: uri);
      } else {
        _memoryOutputs[version.versionId] = outputBytes;
      }
    }
    _documents.removeWhere((d) => d.documentId == doc.documentId);
    _documents.add(doc);
    _versions.insert(0, stored);
    await _persist();
    notifyListeners();
    return stored;
  }

  Future<Uint8List?> readOutput(DocumentVersion version) async {
    final mem = _memoryOutputs[version.versionId];
    if (mem != null) return mem;
    return _store?.readOutput(version.outputLocalUri);
  }

  Future<void> markUnlocked(String versionId) async {
    final i = _versions.indexWhere((v) => v.versionId == versionId);
    if (i < 0 || _versions[i].exportUnlocked) return;
    _versions[i] = _versions[i].copyWith(exportUnlocked: true);
    await _persist();
    notifyListeners();
  }

  Future<void> renameDocument(String documentId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final i = _documents.indexWhere((d) => d.documentId == documentId);
    if (i < 0 || _documents[i].title == trimmed) return;
    _documents[i] = _documents[i].copyWith(title: trimmed);
    await _persist();
    notifyListeners();
  }

  Future<void> deleteVersion(String versionId) async {
    final idx = _versions.indexWhere((v) => v.versionId == versionId);
    if (idx < 0) return;
    final removed = _versions.removeAt(idx);
    _memoryOutputs.remove(versionId);
    await _store?.deleteOutput(removed.outputLocalUri);
    if (!_versions.any((v) => v.documentId == removed.documentId)) {
      _documents.removeWhere((d) => d.documentId == removed.documentId);
    }
    await _persist();
    notifyListeners();
  }

  PortalPreset? presetById(String presetId) => _presetsById[presetId];

  /// A slot counts as done once a compliant output for it is in the vault.
  bool isSlotDone(String presetId) => _versions
      .any((v) => v.presetId == presetId && v.complianceStatus == 'PASSED');

  /// Latest vault version whose preset belongs to [portalName].
  DocumentVersion? latestVersionForPortal(String portalName) {
    for (final v in _versions) {
      if (presetById(v.presetId)?.portalName == portalName) return v;
    }
    return null;
  }

  DocumentRecord? documentFor(DocumentVersion version) {
    for (final d in _documents) {
      if (d.documentId == version.documentId) return d;
    }
    return null;
  }

  Future<void> _persist() async {
    await _store?.saveIndex(List.of(_documents), List.of(_versions));
  }
}
