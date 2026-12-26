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

  /// Number of shared files skipped on launch because they exceeded 25 MB.
  static Future<int> takeDroppedCount() async {
    try {
      return (await _channel.invokeMethod<int>('takeDroppedShareCount')) ?? 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }

  /// Calls [onFiles] whenever files are shared while the app is running, and
  /// [onDropped] when incoming shared files were skipped for exceeding 25 MB.
  static void listen(
    void Function(List<InputFile> files) onFiles, {
    void Function(int count)? onDropped,
  }) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShare') {
        final files = await _read(call.arguments as List<dynamic>?);
        if (files.isNotEmpty) onFiles(files);
      } else if (call.method == 'onShareDropped') {
        final count = call.arguments;
        if (onDropped != null && count is int && count > 0) {
          onDropped(count);
        }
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
