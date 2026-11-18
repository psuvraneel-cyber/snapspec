import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Tiny on-device settings file (`<app documents>/settings.json`).
class SettingsStore {
  final Future<Directory> Function() _dir;

  SettingsStore({Future<Directory> Function()? dir})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  Future<File> _file() async =>
      File('${(await _dir()).path}${Platform.pathSeparator}settings.json');

  Future<Map<String, dynamic>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return {};
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Future<void> save(Map<String, dynamic> values) async {
    try {
      final f = await _file();
      final current = await load();
      current.addAll(values);
      await f.writeAsString(jsonEncode(current), flush: true);
    } catch (_) {
      // Settings are a convenience; never crash on write failure.
    }
  }
}
