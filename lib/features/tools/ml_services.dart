import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/pdf/searchable_pdf.dart';

/// Reads text from an EXIF-free JPEG. Injected so tests can supply results.
typedef OcrFn = Future<List<OcrLine>> Function(Uint8List jpeg);

/// Foreground confidence per pixel for an EXIF-free JPEG of [w] x [h].
typedef SegmentFn = Future<List<double>?> Function(
    Uint8List jpeg, int w, int h);

Future<File> _temp(Uint8List jpeg, String name) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(jpeg, flush: true);
  return f;
}

Future<void> _delete(File f) async {
  try {
    await f.delete();
  } catch (_) {
    // Cache file; the OS clears the cache directory too.
  }
}

/// Google ML Kit text recognition (Latin script, on the phone).
Future<List<OcrLine>> mlKitOcr(Uint8List jpeg) async {
  final file = await _temp(jpeg, 'snapspec_ocr.jpg');
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final result =
        await recognizer.processImage(InputImage.fromFilePath(file.path));
    return [
      for (final block in result.blocks)
        for (final line in block.lines)
          OcrLine(
            line.text,
            line.boundingBox.left,
            line.boundingBox.top,
            line.boundingBox.width,
            line.boundingBox.height,
          ),
    ];
  } finally {
    await recognizer.close();
    await _delete(file);
  }
}

/// Google ML Kit subject segmentation (model from Google Play services, on
/// the phone).
Future<List<double>?> mlKitSegment(Uint8List jpeg, int w, int h) async {
  final file = await _temp(jpeg, 'snapspec_cutout.jpg');
  final segmenter = SubjectSegmenter(
    options: SubjectSegmenterOptions(
      enableForegroundConfidenceMask: true,
      enableForegroundBitmap: false,
      enableMultipleSubjects: SubjectResultOptions(
        enableConfidenceMask: false,
        enableSubjectBitmap: false,
      ),
    ),
  );
  try {
    final r = await segmenter.processImage(InputImage.fromFilePath(file.path));
    final mask = r.foregroundConfidenceMask;
    if (mask == null || mask.length != w * h) return null;
    return mask;
  } finally {
    await segmenter.close();
    await _delete(file);
  }
}
