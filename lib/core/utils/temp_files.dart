import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Temporary files SnapSpec writes for the Android share sheet.
///
/// They live in `<temp>/share/` and are purged at app start and before each
/// new share, so shared documents never pile up in the cache.
class TempFiles {
  TempFiles._();

  /// Overridable in tests.
  static Future<Directory> Function() tempRoot = getTemporaryDirectory;

  static Future<Directory> shareDir() async {
    final dir = Directory('${(await tempRoot()).path}/share');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Deletes everything in the share directory. Never throws.
  static Future<void> purgeShareDir() async {
    try {
      final dir = Directory('${(await tempRoot()).path}/share');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('TempFiles.purgeShareDir: $e');
    }
  }

  /// Purges old share files, then writes [bytes] as [fileName] for sharing.
  static Future<File> writeForShare(String fileName, List<int> bytes) async {
    await purgeShareDir();
    final file = File('${(await shareDir()).path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}
