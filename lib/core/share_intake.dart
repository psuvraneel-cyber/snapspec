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
      }
    }
    return out;
  }
}
