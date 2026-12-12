import 'dart:convert';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_objects.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// 3 pages: bookmark "Chapter N" on page N, a link on every page, a form
/// text field on page 1, title/author set.
Future<Uint8List> richPdf() {
  final d = pw.Document(title: 'FeatureTitle', author: 'FeatureAuthor');
  for (var i = 0; i < 3; i++) {
    d.addPage(pw.Page(
        build: (_) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Outline(name: 'c$i', title: 'Chapter ${i + 1}'),
                pw.Text('Rich page ${i + 1}'),
                pw.UrlLink(
                    destination: 'https://example.org/$i',
                    child: pw.Text('link ${i + 1}')),
                if (i == 0)
                  pw.TextField(name: 'full_name', width: 200, height: 20),
              ],
            )));
  }
  return d.save();
}

Future<Uint8List> plainPdf(int pages) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(build: (_) => pw.Text('Plain page ${i + 1}')));
  }
  return d.save();
}

/// Bookmark title -> page number it opens (null when it no longer points at
/// a page).
Future<Map<String, int?>> bookmarks(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return {
      for (final n in await d.loadOutline()) n.title: n.dest?.pageNumber,
    };
  } finally {
    await d.dispose();
  }
}

Future<List<String>> texts(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    return [
      for (final p in d.pages) ((await p.loadText())?.fullText ?? '').trim()
    ];
  } finally {
    await d.dispose();
  }
}

String firstLine(String t) => t.split(RegExp(r'\r?\n')).first.trim();

Future<int> linkCount(Uint8List pdf) async {
  final d = await PdfDocument.openData(pdf);
  try {
    var n = 0;
    for (final p in d.pages) {
      n += (await p.loadLinks(enableAutoLinkDetection: false)).length;
    }
    return n;
  } finally {
    await d.dispose();
  }
}

/// Whether [s] appears in the file: as raw bytes (literal or UTF-16BE), or
/// as a key, name or text string of any object (objects may sit inside
/// compressed object streams).
bool has(Uint8List pdf, String s) {
  final raw = latin1.decode(pdf, allowInvalid: true);
  if (raw.contains(s)) return true;
  final utf16 =
      s.codeUnits.map((c) => '\u0000${String.fromCharCode(c)}').join();
  if (raw.contains(utf16)) return true;
  final hex =
      s.codeUnits.map((c) => '00${c.toRadixString(16).padLeft(2, '0')}').join();
  if (raw.toLowerCase().contains(hex)) return true;
  final key = s.startsWith('/') ? s.substring(1) : null;
  bool found(Object? v, int depth) {
    if (depth > 20) return false;
    if (v is PdfString) return v.text.contains(s);
    if (v is PdfName) return v.value == key;
    if (v is List) return v.any((x) => found(x, depth + 1));
    if (v is Map<String, Object?>) {
      if (key != null && v.containsKey(key)) return true;
      return v.values.any((x) => found(x, depth + 1));
    }
    if (v is PdfStream) return found(v.dict, depth + 1);
    return false;
  }

  try {
    final f = PdfFile.parse(pdf);
    return f.objectNumbers.any((n) => found(f.get(n), 0));
  } catch (_) {
    return false;
  }
}

void main() {
  late Uint8List rich;
  late int richLinks;

  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
    rich = await richPdf();
    richLinks = await linkCount(rich);
  });

  test('the fixture has every feature (guards the tests below)', () async {
    expect(await bookmarks(rich),
        {'Chapter 1': 1, 'Chapter 2': 2, 'Chapter 3': 3});
    expect(richLinks, greaterThanOrEqualTo(3));
    expect(has(rich, 'FeatureTitle'), isTrue);
    expect(has(rich, 'full_name'), isTrue);
  });

  group('Organise keeps document features', () {
    test('bookmarks follow their pages when reordered', () async {
      final out = await PdfTools.organize(
          rich, const [PageEdit(2), PageEdit(0, 1), PageEdit(1)]);
      expect((await texts(out)).map(firstLine),
          ['Rich page 3', 'Rich page 1', 'Rich page 2']);
      expect(await bookmarks(out),
          {'Chapter 1': 2, 'Chapter 2': 3, 'Chapter 3': 1});
      expect(await linkCount(out), richLinks);
      expect(has(out, 'FeatureTitle'), isTrue);
      expect(has(out, 'FeatureAuthor'), isTrue);
      expect(has(out, '/AcroForm'), isTrue);
      expect(has(out, 'full_name'), isTrue);
    });

    test('a deleted page drops out of the page list, others keep theirs',
        () async {
      final out =
          await PdfTools.organize(rich, const [PageEdit(2), PageEdit(0)]);
      final b = await bookmarks(out);
      expect(b['Chapter 1'], 2);
      expect(b['Chapter 3'], 1);
      expect(await PdfTools.pageCount(out), 2);
    });

    test('the same page twice still works', () async {
      final out = await PdfTools.organize(
          rich, const [PageEdit(0), PageEdit(0, 2), PageEdit(1)]);
      // Page 2 is upside down, so compare its words regardless of order.
      List<String> words(String t) => (firstLine(t).split(' ')..sort());
      final t = await texts(out);
      expect([
        for (final p in t) words(p)
      ], [
        words('Rich page 1'),
        words('Rich page 1'),
        words('Rich page 2'),
      ]);
      final d = await PdfDocument.openData(out);
      try {
        expect(d.pages.map((p) => p.rotation), [
          PdfPageRotation.none,
          PdfPageRotation.clockwise180,
          PdfPageRotation.none,
        ]);
      } finally {
        await d.dispose();
      }
      expect((await bookmarks(out))['Chapter 1'], 1);
    });
  });

  test('Split: every part keeps title, form and bookmarks for its pages',
      () async {
    final parts = await PdfTools.split(rich, const [
      [0],
      [1, 2]
    ]);
    expect(parts, hasLength(2));
    expect(await bookmarks(parts[0]), containsPair('Chapter 1', 1));
    expect(await bookmarks(parts[1]),
        allOf(containsPair('Chapter 2', 1), containsPair('Chapter 3', 2)));
    for (final p in parts) {
      expect(has(p, 'FeatureTitle'), isTrue);
    }
    expect(has(parts[0], 'full_name'), isTrue);
    expect(await linkCount(parts[0]) + await linkCount(parts[1]), richLinks);
  });

  group('Merge', () {
    test('keeps the first file\'s features, links from all files', () async {
      final plain = await plainPdf(2);
      final out = await PdfTools.merge([rich, plain]);
      expect(await PdfTools.pageCount(out), 5);
      expect((await texts(out)).map(firstLine), [
        'Rich page 1',
        'Rich page 2',
        'Rich page 3',
        'Plain page 1',
        'Plain page 2'
      ]);
      expect(await bookmarks(out),
          {'Chapter 1': 1, 'Chapter 2': 2, 'Chapter 3': 3});
      expect(has(out, 'FeatureTitle'), isTrue);
      expect(has(out, 'full_name'), isTrue);
    });

    test('links on pages from later files survive', () async {
      final plain = await plainPdf(1);
      final out = await PdfTools.merge([plain, rich]);
      expect(await PdfTools.pageCount(out), 4);
      expect(await linkCount(out), richLinks);
    });

    test('merging a file with itself works', () async {
      final out = await PdfTools.merge([rich, rich]);
      expect(await PdfTools.pageCount(out), 6);
    });
  });

  test('rotation is applied on top of a page\'s own rotation', () async {
    final turned = await PdfTools.organize(rich, const [PageEdit(0, 1)]);
    final again = await PdfTools.organize(turned, const [PageEdit(0, 1)]);
    final d = await PdfDocument.openData(again);
    try {
      expect(d.pages.first.rotation, PdfPageRotation.clockwise180);
    } finally {
      await d.dispose();
    }
  });

  test('pdf package format sanity', () {
    expect(pdfw.PdfPageFormat.a4.width, greaterThan(0));
  });
}
