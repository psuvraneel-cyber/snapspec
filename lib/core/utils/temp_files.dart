import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../security/file_validator.dart';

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

  /// Deletes everything in the outbound share directory (`<temp>/share/`).
  /// Never throws.
  static Future<void> purgeShareDir() async {
    try {
      final dir = Directory('${(await tempRoot()).path}/share');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('TempFiles.purgeShareDir: $e');
    }
  }

  /// Deletes orphaned inbound share copies (`<temp>/shared/` written by
  /// `MainActivity.kt` during Share/Open-with). Never throws.
  static Future<void> purgeInboundShareDir() async {
    try {
      final dir = Directory('${(await tempRoot()).path}/shared');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('TempFiles.purgeInboundShareDir: $e');
    }
  }

  /// Purges old share files, then writes [bytes] as [fileName] for sharing.
  static Future<File> writeForShare(String fileName, List<int> bytes) async {
    await purgeShareDir();
    final safe = FileInputValidator.sanitizeExportFilename(fileName);
    final file = File('${(await shareDir()).path}/$safe');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Purges old share files once, then writes all [files] for one share.
  /// Duplicate names get a number so none overwrite each other.
  static Future<List<File>> writeManyForShare(
      List<(String name, List<int> bytes)> files) async {
    await purgeShareDir();
    final dir = await shareDir();
    final used = <String>{};
    final out = <File>[];
    for (final (rawName, bytes) in files) {
      final name = FileInputValidator.sanitizeExportFilename(rawName);
      var n = name;
      var i = 2;
      while (!used.add(n.toLowerCase())) {
        final dot = name.lastIndexOf('.');
        final candidate = dot > 0
            ? '${name.substring(0, dot)}_($i)${name.substring(dot)}'
            : '${name}_($i)';
        n = FileInputValidator.sanitizeExportFilename(candidate);
        i++;
      }
      final f = File('${dir.path}/$n');
      await f.writeAsBytes(bytes, flush: true);
      out.add(f);
    }
    return out;
  }
}
