import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_objects.dart';
import 'package:document_shrinking/core/pdf/pdf_tidy.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

const corpus = 'tool/benchmark/corpus/pdf';

Uint8List load(String name) => File('$corpus/$name').readAsBytesSync();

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
        final src = load(name);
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
        final src = load(name);
        final out = tidyPdf(TidyJob(src))!;
        expect(await pageTexts(out), await pageTexts(src), reason: name);
      }
    });

    test('PDF/A-1 files keep a classic cross-reference table', () {
      final out = tidyPdf(TidyJob(load('pdfa_1b.pdf')))!;
      final text = latin1Text(out);
      expect(text.contains('/ObjStm'), isFalse);
      expect(text.contains('\nxref\n'), isTrue);
      expect(xmpOfPdf(out), contains('pdfaid:part'));
    });

    test('strings, names and numbers survive a round trip', () {
      final f = PdfFile.parse(load('rich_features.pdf'));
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
      final src = load('vec_5_a4.pdf');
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
      final a = load('rich_features.pdf');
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
      final out =
          await PdfTools.merge([load('rich_features.pdf'), load('mixed.pdf')]);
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
      final mixedIn =
          await PdfTools.merge([load('pdfa_1b.pdf'), load('vec_5_a4.pdf')]);
      expect(xmpOfPdf(mixedIn) ?? '', isNot(contains('pdfaid:part')));
      final pure =
          await PdfTools.merge([load('pdfa_1b.pdf'), load('pdfa_1b.pdf')]);
      expect(xmpOfPdf(pure), contains('pdfaid:part'));
    });

    test('merged text pages are no bigger than the inputs together', () async {
      final a = load('vec_20_a4.pdf'), b = load('vec_20_letter.pdf');
      final out = await PdfTools.merge([a, b]);
      expect(out.length, lessThan(a.length + b.length));
      expect((await pageTexts(out)).length, 40);
    });
  });

  group('Split and Organise', () {
    test('a split part only keeps bookmarks to its own pages', () async {
      final parts = await PdfTools.split(load('rich_features.pdf'), [
        [0],
        [1, 2],
      ]);
      expect(outlineTitles(parts[0]), ['Chapter 1']);
      expect(outlineTitles(parts[1]), ['Chapter 2', 'Chapter 3']);
    });

    test('removing a page in Organise removes its bookmark', () async {
      final out = await PdfTools.organize(
          load('rich_features.pdf'), const [PageEdit(0), PageEdit(2)]);
      expect(outlineTitles(out), ['Chapter 1', 'Chapter 3']);
      expect(formFieldCount(out), greaterThan(0));
    });
  });
}
