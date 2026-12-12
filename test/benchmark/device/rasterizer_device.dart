// On-device check of the messages Compress PDF / Studio PDF slots show for
// damaged files. PdfRasterizer uses the printing plugin (Android PdfRenderer),
// so this can only run on a device. tool/benchmark/run_device_rasterizer.sh
// copies it to integration_test/ for the run.
import 'dart:convert';
import 'dart:typed_data';

import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/pdf_rasterizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pdf/widgets.dart' as pw;

// ignore: avoid_print
void emit(Map<String, Object?> m) => print('BENCH_RESULT ${jsonEncode(m)}');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('damaged PDFs give a clear, non-password message', (t) async {
    final d = pw.Document();
    for (var i = 0; i < 5; i++) {
      d.addPage(pw.Page(build: (_) => pw.Text('Page ${i + 1}')));
    }
    final good = await d.save();
    final cases = <String, Uint8List>{
      'good': good,
      'truncated':
          Uint8List.fromList(good.sublist(0, (good.length * 0.55).round())),
      'jpeg_renamed':
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(200, 0)]),
      'empty': Uint8List(0),
    };
    final results = <String, String>{};
    for (final e in cases.entries) {
      try {
        final pages = await PdfRasterizer.rasterize(e.value)
            .timeout(const Duration(seconds: 30));
        results[e.key] = 'ok: ${pages.length} pages';
      } on ShrinkException catch (x) {
        results[e.key] = 'error: ${x.message}';
      } catch (x) {
        results[e.key] = 'UNCAUGHT ${x.runtimeType}: $x';
      }
    }
    emit({'kind': 'rasterizer', ...results});
    expect(results['good'], 'ok: 5 pages');
    for (final k in ['truncated', 'jpeg_renamed', 'empty']) {
      expect(results[k], startsWith('error:'), reason: k);
      expect(results[k]!.toLowerCase(), isNot(contains('password')), reason: k);
    }
  });
}
