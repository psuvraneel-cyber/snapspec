// On-device benchmark (ML Kit + engine timings). Not a *_test.dart file so
// the host suite ignores it; tool/benchmark/run_device.sh copies it to
// integration_test/ for the run and removes it afterwards.
//
// Every result is printed as one line: BENCH_RESULT {json}
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/page_ranges.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/photo/id_photo.dart';
import 'package:document_shrinking/core/photo/image_converter.dart';
import 'package:document_shrinking/features/tools/ml_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'corpus_data.g.dart';

// ignore: avoid_print
void emit(Map<String, Object?> m) => print('BENCH_RESULT ${jsonEncode(m)}');

Future<(T, List<int>)> timed3<T>(Future<T> Function() f) async {
  final t = <int>[];
  late T r;
  for (var i = 0; i < 3; i++) {
    final sw = Stopwatch()..start();
    r = await f();
    t.add(sw.elapsedMilliseconds);
  }
  return (r, t);
}

Uint8List b(String key) => base64Decode(deviceCorpus[key]!);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    PdfTools.initializer = pdfrxFlutterInitialize;
    await PdfTools.ensureInitialized();
  });

  testWidgets('OCR accuracy + timing (ML Kit Latin)', (tester) async {
    for (final k in deviceCorpus.keys
        .where((k) => k.startsWith('ocr/') || k.startsWith('scan/'))) {
      final jpeg = b(k);
      try {
        final (lines, ms) = await timed3(() => mlKitOcr(jpeg));
        emit({
          'kind': 'ocr',
          'input': k,
          'ms': ms,
          'text': lines.map((l) => l.text).join('\n'),
          'boxes': [
            for (final l in lines) [l.left, l.top, l.width, l.height]
          ]
        });
      } catch (e) {
        emit({'kind': 'ocr', 'input': k, 'error': '$e'});
      }
    }
    // 10-page OCR timing: scan pages 1-5 twice.
    final scans =
        deviceCorpus.keys.where((k) => k.startsWith('scan/')).toList();
    final sw = Stopwatch()..start();
    for (var i = 0; i < 10; i++) {
      await mlKitOcr(b(scans[i % scans.length]));
    }
    emit({'kind': 'ocr_10page', 'ms': sw.elapsedMilliseconds});
  });

  testWidgets('Face detection guides on synthetic portraits', (tester) async {
    final dir = await getTemporaryDirectory();
    final det = FaceDetector(
        options: FaceDetectorOptions(
            enableContours: true, performanceMode: FaceDetectorMode.accurate));
    for (final k in deviceCorpus.keys.where((k) => k.startsWith('portrait/'))) {
      final f = File('${dir.path}/face.jpg')..writeAsBytesSync(b(k));
      try {
        final faces = await det.processImage(InputImage.fromFilePath(f.path));
        emit({
          'kind': 'face',
          'input': k,
          'faces': [
            for (final x in faces)
              [
                x.boundingBox.left,
                x.boundingBox.top,
                x.boundingBox.width,
                x.boundingBox.height
              ]
          ]
        });
      } catch (e) {
        emit({'kind': 'face', 'input': k, 'error': '$e'});
      }
    }
    await det.close();
  });

  testWidgets('Subject segmentation masks', (tester) async {
    for (final k in deviceCorpus.keys.where((k) => k.startsWith('cutout/'))) {
      final jpeg = b(k);
      final d = img.decodeJpg(jpeg)!;
      try {
        final sw = Stopwatch()..start();
        final m = await mlKitSegment(jpeg, d.width, d.height)
            .timeout(const Duration(seconds: 60));
        final ms = sw.elapsedMilliseconds;
        if (m == null) {
          emit({'kind': 'seg', 'input': k, 'error': 'null mask', 'ms': ms});
          continue;
        }
        // Downsample 4x to keep the log small: mean confidence per 4x4 block.
        final w = d.width ~/ 4, h = d.height ~/ 4;
        final out = Uint8List(w * h);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            out[y * w + x] = (m[(y * 4) * d.width + x * 4] * 255).round();
          }
        }
        emit({
          'kind': 'seg',
          'input': k,
          'ms': ms,
          'w': w,
          'h': h,
          'mask_b64': base64Encode(out)
        });
      } catch (e) {
        emit({'kind': 'seg', 'input': k, 'error': '$e'});
      }
    }
  });

  testWidgets('Engine timings on device', (tester) async {
    final vec5 = b('pdf/vec_5_a4.pdf');
    var (_, ms) = await timed3(() => PdfTools.merge([vec5, vec5, vec5, vec5]));
    emit({'kind': 'perf', 'case': 'merge_20pages', 'ms': ms});
    final v100 = b('pdf/vec_100_a4.pdf');
    (_, ms) = await timed3(
        () => PdfTools.split(v100, [PageRanges.parse('1-3, 5, 8-', 100)]));
    emit({'kind': 'perf', 'case': 'split_100', 'ms': ms});
    final photo = b('image/photo_12mp_plain.jpg');
    (_, ms) =
        await timed3(() => ImageConverter.convert(bytes: photo, name: 'p.jpg'));
    emit({'kind': 'perf', 'case': 'convert_12mp_jpg', 'ms': ms});
    final portrait = b('portrait/p_medium_light.jpg');
    final spec = IdPhotoSpecs.byId('us_passport');
    final c = IdPhotoMaker.computeCrop(
        imageWidth: 1200,
        imageHeight: 1600,
        head: const HeadPosition(topY: 420, chinY: 940, centerX: 600),
        spec: spec);
    (_, ms) = await timed3(() =>
        IdPhotoMaker.make(sourceBytes: portrait, crop: c.crop, spec: spec));
    emit({'kind': 'perf', 'case': 'passport_us', 'ms': ms});
    final tmp = await getTemporaryDirectory();
    emit({
      'kind': 'temp_files',
      'after': [for (final e in tmp.listSync(recursive: true)) e.path]
    });
  });

  // Keep TextRecognitionScript referenced (Latin model is the one bundled).
  test('script', () => expect(TextRecognitionScript.latin.name, 'latin'));
}
