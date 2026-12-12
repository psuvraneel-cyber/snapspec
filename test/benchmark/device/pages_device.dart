// On-device check of Merge / Split / Organise keeping document features
// (PDFium page arrangement over FFI on pdfrx's worker isolate). Not a
// *_test.dart file: tool/benchmark/run_device_pages.sh copies it to
// integration_test/ for the run.
import 'dart:convert';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

// ignore: avoid_print
void emit(Map<String, Object?> m) => print('BENCH_RESULT ${jsonEncode(m)}');

Future<Uint8List> richPdf() {
  final d = pw.Document(title: 'FeatureTitle', author: 'FeatureAuthor');
  for (var i = 0; i < 3; i++) {
    d.addPage(pw.Page(
        build: (_) => pw.Column(children: [
              pw.Outline(name: 'c$i', title: 'Chapter ${i + 1}'),
              pw.Text('Rich page ${i + 1}'),
              if (i == 0)
                pw.TextField(name: 'full_name', width: 200, height: 20),
            ])));
  }
  return d.save();
}

Future<Map<String, int?>> bookmarks(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return {for (final n in await d.loadOutline()) n.title: n.dest?.pageNumber};
  } finally {
    await d.dispose();
  }
}

Future<List<String>> firstLines(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return [
      for (final p in d.pages)
        ((await p.loadText())?.fullText ?? '')
            .split(RegExp(r'\r?\n'))
            .first
            .trim()
    ];
  } finally {
    await d.dispose();
  }
}

bool hasForm(Uint8List pdf) =>
    latin1.decode(pdf, allowInvalid: true).contains('full_name');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    PdfTools.initializer = pdfrxFlutterInitialize;
    await PdfTools.ensureInitialized();
  });

  testWidgets('organise, split and merge keep features on Android', (t) async {
    final rich = await richPdf();
    final org = await PdfTools.organize(
        rich, const [PageEdit(2), PageEdit(0, 1), PageEdit(1)]);
    final orgLines = await firstLines(org);
    final orgMarks = await bookmarks(org);
    final parts = await PdfTools.split(rich, const [
      [0],
      [1, 2]
    ]);
    final partMarks = [for (final p in parts) await bookmarks(p)];
    final plain = pw.Document()
      ..addPage(pw.Page(build: (_) => pw.Text('Plain page 1')));
    final merged = await PdfTools.merge([rich, await plain.save()]);
    final mergedLines = await firstLines(merged);
    final mergedMarks = await bookmarks(merged);
    emit({
      'kind': 'pages',
      'organize_lines': orgLines,
      'organize_bookmarks': orgMarks,
      'organize_form': hasForm(org),
      'split_bookmarks': partMarks,
      'split_form_part1': hasForm(parts[0]),
      'merge_lines': mergedLines,
      'merge_bookmarks': mergedMarks,
      'merge_form': hasForm(merged),
    });
    expect(orgLines, ['Rich page 3', 'Rich page 1', 'Rich page 2']);
    expect(orgMarks, {'Chapter 1': 2, 'Chapter 2': 3, 'Chapter 3': 1});
    expect(hasForm(org), isTrue);
    expect(partMarks[0]['Chapter 1'], 1);
    expect(partMarks[1]['Chapter 2'], 1);
    expect(partMarks[1]['Chapter 3'], 2);
    expect(hasForm(parts[0]), isTrue);
    expect(mergedLines,
        ['Rich page 1', 'Rich page 2', 'Rich page 3', 'Plain page 1']);
    expect(mergedMarks, {'Chapter 1': 1, 'Chapter 2': 2, 'Chapter 3': 3});
    expect(hasForm(merged), isTrue);
  });
}
