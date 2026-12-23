@Timeout(Duration(seconds: 90))
library;

import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_objects.dart';
import 'package:document_shrinking/core/pdf/pdf_tidy.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

const corpus = 'tool/benchmark/corpus/pdf';

final Map<String, Uint8List> _generatedCache = {};

Future<Uint8List> load(String name) async {
  final f = File('$corpus/$name');
  if (f.existsSync()) return f.readAsBytesSync();
  final cached = _generatedCache[name];
  if (cached != null) return cached;
  final built = await _buildFallbackPdf(name);
  _generatedCache[name] = built;
  return built;
}

Future<Uint8List> _vecPdf(int pages,
    {pdfw.PdfPageFormat format = pdfw.PdfPageFormat.a4,
    String prefix = 'Benchmark'}) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(
      pageFormat: format,
      build: (_) => pw.Text('$prefix page ${i + 1} of $pages',
          style: const pw.TextStyle(fontSize: 16)),
    ));
  }
  return d.save();
}

Uint8List _withOutlinesAndExtras(
  Uint8List base, {
  required List<String> titles,
  List<String> formFieldNames = const [],
  String? xmpPacket,
}) {
  final f = PdfFile.parse(base);
  final w = PdfRewriter(f);
  final catalogRef = w.trailer['Root'] as PdfRef;
  final catalog = Map<String, Object?>.from(w.dict(catalogRef)!);
  final pages = f.pageRefs();

  if (titles.isNotEmpty) {
    final outlinesRef =
        w.add(<String, Object?>{'Type': const PdfName('Outlines')});
    final itemRefs = <PdfRef>[
      for (var i = 0; i < titles.length; i++) w.add(<String, Object?>{}),
    ];
    for (var i = 0; i < titles.length; i++) {
      w.replace(itemRefs[i], <String, Object?>{
        'Title': PdfString.fromText(titles[i]),
        'Parent': outlinesRef,
        'Dest': [pages[i], const PdfName('Fit')],
        if (i > 0) 'Prev': itemRefs[i - 1],
        if (i + 1 < itemRefs.length) 'Next': itemRefs[i + 1],
      });
    }
    w.replace(outlinesRef, <String, Object?>{
      'Type': const PdfName('Outlines'),
      'First': itemRefs.first,
      'Last': itemRefs.last,
      'Count': itemRefs.length,
    });
    catalog['Outlines'] = outlinesRef;
  }

  if (formFieldNames.isNotEmpty) {
    final fieldRefs = <PdfRef>[];
    final p0Ref = pages.first;
    final p0 = Map<String, Object?>.from(w.dict(p0Ref)!);
    final annots = List<Object?>.from(w.array(p0['Annots']) ?? const []);
    for (var i = 0; i < formFieldNames.length; i++) {
      final ref = w.add(<String, Object?>{
        'Type': const PdfName('Annot'),
        'Subtype': const PdfName('Widget'),
        'FT': const PdfName('Tx'),
        'T': PdfString.fromText(formFieldNames[i]),
        'V': PdfString.fromText('sample'),
        'Rect': [72, 500 - i * 40, 272, 524 - i * 40],
        'P': p0Ref,
      });
      fieldRefs.add(ref);
      annots.add(ref);
    }
    p0['Annots'] = annots;
    w.replace(p0Ref, p0);
    catalog['AcroForm'] = <String, Object?>{'Fields': fieldRefs};
  }

  if (xmpPacket != null) {
    final meta = w.add(PdfStream(
      <String, Object?>{
        'Type': const PdfName('Metadata'),
        'Subtype': const PdfName('XML'),
      },
      Uint8List.fromList(utf8.encode(xmpPacket)),
    ));
    catalog['Metadata'] = meta;
  }

  w.replace(catalogRef, catalog);
  return w.save(objectStreams: false);
}

Future<Uint8List> _buildFallbackPdf(String name) async {
  switch (name) {
    case 'vec_1_a4.pdf':
      return _vecPdf(1);
    case 'vec_5_a4.pdf':
      return _vecPdf(5);
    case 'vec_5_letter.pdf':
      return _vecPdf(5, format: pdfw.PdfPageFormat.letter);
    case 'vec_20_a4.pdf':
      return _vecPdf(20);
    case 'vec_20_letter.pdf':
      return _vecPdf(20, format: pdfw.PdfPageFormat.letter);
    case 'vec_100_a4.pdf':
      return _vecPdf(100);
    case 'fonts_embedded.pdf':
      final ttfBytes =
          File('assets/fonts/PlusJakartaSans/PlusJakartaSans-Regular.ttf')
              .readAsBytesSync();
      final font = pw.Font.ttf(ttfBytes.buffer.asByteData());
      final d = pw.Document();
      d.addPage(pw.Page(
        pageFormat: pdfw.PdfPageFormat.a4,
        build: (_) => pw.Text('Cafe uber 100 EUR - naive facade',
            style: pw.TextStyle(font: font, fontSize: 20)),
      ));
      return d.save();
    case 'scan_5.pdf':
      final im = img.Image(width: 240, height: 320);
      img.fill(im, color: img.ColorRgb8(230, 230, 230));
      final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 75));
      final d = pw.Document();
      for (var i = 0; i < 5; i++) {
        d.addPage(pw.Page(
          pageFormat: pdfw.PdfPageFormat.a4,
          build: (_) => pw.Column(children: [
            pw.Text('Scanned page ${i + 1}'),
            pw.Image(pw.MemoryImage(jpg), width: 200, height: 260),
          ]),
        ));
      }
      return d.save();
    case 'pdfa_1b.pdf':
      return _withOutlinesAndExtras(
        await _vecPdf(2, prefix: 'PDFA'),
        titles: const [],
        xmpPacket: '<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>'
            '<x:xmpmeta xmlns:x="adobe:ns:meta/">'
            '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
            '<rdf:Description rdf:about="" xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/">'
            '<pdfaid:part>1</pdfaid:part><pdfaid:conformance>B</pdfaid:conformance>'
            '</rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>',
      );
    case 'rich_features.pdf':
      return _withOutlinesAndExtras(
        await _vecPdf(3, prefix: 'Rich'),
        titles: const ['Chapter 1', 'Chapter 2', 'Chapter 3'],
        formFieldNames: const ['full_name', 'agree'],
      );
    case 'mixed.pdf':
      final im = img.Image(width: 120, height: 80);
      img.fill(im, color: img.ColorRgb8(40, 120, 200));
      final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 80));
      final d = pw.Document();
      for (var i = 0; i < 4; i++) {
        d.addPage(pw.Page(
          pageFormat: pdfw.PdfPageFormat.a4,
          build: (_) => pw.Column(children: [
            pw.Text('Mixed page ${i + 1}'),
            pw.Image(pw.MemoryImage(jpg), width: 120, height: 80),
          ]),
        ));
      }
      return _withOutlinesAndExtras(
        await d.save(),
        titles: const ['Mixed 1', 'Mixed 2', 'Mixed 3', 'Mixed 4'],
      );
    default:
      throw StateError('Unknown corpus PDF fixture: $name');
  }
}

/// Opens fully in memory (pdfrx's streamed open can stall on the Windows
/// test host for files over 1 MB).
Future<PdfDocument> openMem(Uint8List b) => PdfDocument.openCustom(
      read: (buf, pos, size) {
        final n =
            (pos + size > b.length ? b.length - pos : size).clamp(0, size);
        for (var i = 0; i < n; i++) {
          buf[i] = b[pos + i];
        }
        return n;
      },
      fileSize: b.length,
      sourceName: 'mem.pdf',
      maxSizeToCacheOnMemory: b.length,
    );

Future<List<String>> pageTexts(Uint8List b) async {
  final d = await openMem(b);
  try {
    return [
      for (final p in d.pages)
        ((await p.loadText())?.fullText ?? '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
    ];
  } finally {
    await d.dispose();
  }
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  group('Reader and writer', () {
    final small = [
      'rich_features.pdf',
      'pdfa_1b.pdf',
      'fonts_embedded.pdf',
      'vec_1_a4.pdf',
      'vec_5_letter.pdf',
      'vec_20_a4.pdf',
      'vec_100_a4.pdf',
    ];
    for (final name in small) {
      test('$name: compact rewrite keeps every page and its text', () async {
        final src = await load(name);
        final out = tidyPdf(TidyJob(src))!;
        expect(await pageTexts(out), await pageTexts(src));
        // Never bigger than the original by more than a few bytes.
        expect(out.length, lessThan(src.length + 64), reason: name);
        // The rewrite reads back.
        final again = PdfFile.parse(out);
        expect(again.pageRefs().length, PdfFile.parse(src).pageRefs().length);
      });
    }

    test('big scan and mixed files read back too', () async {
      for (final name in ['scan_5.pdf', 'mixed.pdf']) {
        final src = await load(name);
        final out = tidyPdf(TidyJob(src))!;
        expect(await pageTexts(out), await pageTexts(src), reason: name);
      }
    });

    test('PDF/A-1 files keep a classic cross-reference table', () async {
      final out = tidyPdf(TidyJob(await load('pdfa_1b.pdf')))!;
      final text = latin1Text(out);
      expect(text.contains('/ObjStm'), isFalse);
      expect(text.contains('\nxref\n'), isTrue);
      expect(xmpOfPdf(out), contains('pdfaid:part'));
    });

    test('strings, names and numbers survive a round trip', () async {
      final f = PdfFile.parse(await load('rich_features.pdf'));
      final w = PdfRewriter(f);
      final info = w.add({
        'Title': PdfString.fromText('Résumé (draft) \\ 1'),
        'Subject': PdfString.fromText('हिंदी'),
        'Odd#Name': const PdfName('A B#C'),
        'N': -0.25,
        'Arr': [1, 2.5, true, null, const PdfName('X')],
      });
      w.trailer = {...w.trailer, 'Info': info};
      final out = PdfFile.parse(w.save());
      final d = out.dict(out.trailer['Info'])!;
      expect((d['Title'] as PdfString).text, 'Résumé (draft) \\ 1');
      expect((d['Subject'] as PdfString).text, 'हिंदी');
      expect(d['Odd#Name'], const PdfName('A B#C'));
      expect(d['N'], -0.25);
      expect(d['Arr'], [1, 2.5, true, null, const PdfName('X')]);
    });

    test('a damaged cross-reference table is rebuilt', () async {
      final src = await load('vec_5_a4.pdf');
      final text = latin1Text(src);
      final at = text.lastIndexOf('startxref');
      final broken = Uint8List.fromList(
          [...src.sublist(0, at), ...'startxref\n999999\n%%EOF\n'.codeUnits]);
      final out = tidyPdf(TidyJob(broken))!;
      expect(await pageTexts(out), await pageTexts(src));
    });
  });

  group('Merge', () {
    test('form fields of every file are in the form; names stay unique',
        () async {
      final a = await load('rich_features.pdf');
      final out = await PdfTools.merge([a, a]);
      expect(formFieldCount(a), 2);
      expect(formFieldCount(out), 4);
      final f = PdfFile.parse(out);
      final names = [
        for (final r in f.array(f.dict(f.catalog!['AcroForm'])!['Fields'])!)
          (f.dict(r)!['T'] as PdfString).text
      ];
      expect(names.toSet(), hasLength(4));
    });

    test('bookmarks of every file are kept and point at their pages', () async {
      final out = await PdfTools.merge(
          [await load('rich_features.pdf'), await load('mixed.pdf')]);
      expect(outlineTitles(out), [
        'Chapter 1',
        'Chapter 2',
        'Chapter 3',
        'Mixed 1',
        'Mixed 2',
        'Mixed 3',
        'Mixed 4',
      ]);
      // "Mixed 1" points at page 4 of the merged file (after 3 pages).
      final f = PdfFile.parse(out);
      final pages = f.pageRefs();
      var item = f.dict(f.dict(f.catalog!['Outlines'])!['First']);
      for (var i = 0; i < 3; i++) {
        item = f.dict(item!['Next']);
      }
      final dest = (f.resolve(item!['Dest']) as List).first as PdfRef;
      expect(pages.indexOf(dest), 3);
    });

    test('a PDF/A claim is dropped when not every file is PDF/A', () async {
      final mixedIn = await PdfTools.merge(
          [await load('pdfa_1b.pdf'), await load('vec_5_a4.pdf')]);
      expect(xmpOfPdf(mixedIn) ?? '', isNot(contains('pdfaid:part')));
      final pure = await PdfTools.merge(
          [await load('pdfa_1b.pdf'), await load('pdfa_1b.pdf')]);
      expect(xmpOfPdf(pure), contains('pdfaid:part'));
    });

    test('merged text pages are no bigger than the inputs together', () async {
      final a = await load('vec_20_a4.pdf'),
          b = await load('vec_20_letter.pdf');
      final out = await PdfTools.merge([a, b]);
      expect(out.length, lessThan(a.length + b.length));
      expect((await pageTexts(out)).length, 40);
    });
  });

  group('Split and Organise', () {
    test('a split part only keeps bookmarks to its own pages', () async {
      final parts = await PdfTools.split(await load('rich_features.pdf'), [
        [0],
        [1, 2],
      ]);
      expect(outlineTitles(parts[0]), ['Chapter 1']);
      expect(outlineTitles(parts[1]), ['Chapter 2', 'Chapter 3']);
    });

    test('removing a page in Organise removes its bookmark', () async {
      final out = await PdfTools.organize(
          await load('rich_features.pdf'), const [PageEdit(0), PageEdit(2)]);
      expect(outlineTitles(out), ['Chapter 1', 'Chapter 3']);
      expect(formFieldCount(out), greaterThan(0));
    });
  });
}
