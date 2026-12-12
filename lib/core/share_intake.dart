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
    Directory? batchDir;
    for (final item in raw) {
      try {
        final map = Map<String, dynamic>.from(item as Map);
        final file = File(map['path'] as String);
        batchDir ??= file.parent;
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          out.add(InputFile(bytes, map['name'] as String));
          await deleteQuietly(file);
        }
      } catch (_) {
        // Ignore a single vanished cache entry so other shared files survive.
      }
    }
    // Remove the native copy batch folder once it is empty.
    if (batchDir != null) {
      try {
        if (await batchDir.exists() && await batchDir.list().isEmpty) {
          await batchDir.delete();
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
