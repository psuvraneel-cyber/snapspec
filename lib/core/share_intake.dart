import 'dart:io';

import 'package:flutter/services.dart';

import '../models/input_file.dart';

/// Files shared into SnapSpec from other apps (Android "Share" menu).
class ShareIntake {
  static const _channel = MethodChannel('snapspec/share');

  /// Files the app was launched with, if any. Safe on platforms without the
  /// native handler (returns an empty list).
  static Future<List<InputFile>> initial() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getInitialShare');
      return _read(raw);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Calls [onFiles] whenever files are shared while the app is running.
  static void listen(void Function(List<InputFile> files) onFiles) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShare') {
        final files = await _read(call.arguments as List<dynamic>?);
        if (files.isNotEmpty) onFiles(files);
      }
    });
  }

  static Future<List<InputFile>> _read(List<dynamic>? raw) async {
    if (raw == null) return const [];
    final out = <InputFile>[];
    for (final item in raw) {
      final map = Map<String, dynamic>.from(item as Map);
      final file = File(map['path'] as String);
      if (await file.exists()) {
        out.add(InputFile(await file.readAsBytes(), map['name'] as String));
        await deleteQuietly(file);
      }
    }
    // Remove the native copy folder once it is empty.
    if (raw.isNotEmpty) {
      final first = Map<String, dynamic>.from(raw.first as Map);
      final dir = File(first['path'] as String).parent;
      try {
        if (await dir.exists() && await dir.list().isEmpty) {
          await dir.delete();
        }
      } catch (_) {
        // Cache folder cleanup is best-effort; Android clears cache anyway.
      }
    }
    return out;
  }

  /// Deletes [file], ignoring errors (it is a cache copy).
  static Future<void> deleteQuietly(File file) async {
    try {
      await file.delete();
    } catch (_) {
      // Best-effort: the OS clears the cache directory too.
    }
  }
}
