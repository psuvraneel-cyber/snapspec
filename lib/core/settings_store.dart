import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where display settings are kept.
abstract class SettingsStoreBase {
  Future<Map<String, dynamic>> load();
  Future<void> save(Map<String, dynamic> values);
}

/// Settings kept in memory only (tests and previews). Completes in a
/// microtask (no file I/O), so widget tests need no real-time waits.
class MemorySettingsStore implements SettingsStoreBase {
  final Map<String, dynamic> values;

  MemorySettingsStore([Map<String, dynamic>? initial]) : values = {...?initial};

  @override
  Future<Map<String, dynamic>> load() =>
      Future.value(Map<String, dynamic>.of(values));

  @override
  Future<void> save(Map<String, dynamic> newValues) {
    values.addAll(newValues);
    return Future.value();
  }
}

/// Tiny on-device settings file (`<app documents>/settings.json`).
class SettingsStore implements SettingsStoreBase {
  final Future<Directory> Function() _dir;

  SettingsStore({Future<Directory> Function()? dir})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  Future<File> _file() async =>
      File('${(await _dir()).path}${Platform.pathSeparator}settings.json');

  Map<String, dynamic>? _cached;

  Future<Map<String, dynamic>?> _readJsonFile(File f) async {
    try {
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>> load() async {
    final f = await _file();
    final primary = await _readJsonFile(f);
    if (primary != null) {
      _cached = Map<String, dynamic>.of(primary);
      return primary;
    }
    final backup = await _readJsonFile(File('${f.path}.bak'));
    if (backup != null) {
      _cached = Map<String, dynamic>.of(backup);
      return backup;
    }
    return _cached != null ? Map<String, dynamic>.of(_cached!) : {};
  }

  /// Saves run one after another, so two quick saves (for example the theme
  /// and the free-use count) never overwrite each other.
  Future<void> _queue = Future.value();

  @override
  Future<void> save(Map<String, dynamic> values) =>
      _queue = _queue.then((_) => _write(values));

  Future<void> _write(Map<String, dynamic> values) async {
    try {
      final f = await _file();
      final current = Map<String, dynamic>.of(_cached ?? await load());
      current.addAll(values);
      _cached = Map<String, dynamic>.of(current);
      final encoded = jsonEncode(current);
      // Keep a backup copy so a transient read failure never wipes settings.
      final bak = File('${f.path}.bak');
      await bak.writeAsString(encoded, flush: true);
      // Write a temporary file and rename it, so a crash mid-write never
      // leaves a half-written settings file.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(encoded, flush: true);
      await tmp.rename(f.path);
    } catch (_) {
      // Settings are a convenience; never crash on write failure.
    }
  }
}
