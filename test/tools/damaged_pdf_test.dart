import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

Future<Uint8List> textPdf(int pages) {
  final d = pw.Document();
  for (var i = 0; i < pages; i++) {
    d.addPage(pw.Page(build: (_) => pw.Text('Page ${i + 1}')));
  }
  return d.save();
}

/// Expects [f] to throw a PdfToolException whose message contains [has] and
/// does not mention a password.
Future<void> expectMessage(Future<Object?> Function() f, String has) async {
  try {
    await f();
    fail('expected a PdfToolException');
  } on PdfToolException catch (e) {
    expect(e.message, contains(has));
    expect(e.message.toLowerCase(), isNot(contains('password')));
  }
}

void main() {
  late Uint8List good, truncated, locked;

  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
    good = await textPdf(5);
    truncated =
        Uint8List.fromList(good.sublist(0, (good.length * 0.55).round()));
    locked = File('test/fixtures/locked_secret.pdf').readAsBytesSync();
  });

  group('cut-off PDF is reported as damaged, not password-protected', () {
    test('pageCount',
        () => expectMessage(() => PdfTools.pageCount(truncated), 'damaged'));
    test(
        'merge',
        () =>
            expectMessage(() => PdfTools.merge([truncated, good]), 'damaged'));
    test(
        'split',
        () => expectMessage(
            () => PdfTools.split(truncated, [
                  [0]
                ]),
            'damaged'));
    test(
        'organize',
        () => expectMessage(
            () => PdfTools.organize(truncated, const [PageEdit(0)]),
            'damaged'));
    test('renderPages',
        () => expectMessage(() => PdfTools.renderPages(truncated), 'damaged'));
    test('stampPages', () {
      final png =
          Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
      return expectMessage(
          () => PdfTools.stampPages(truncated, [
                PageStamp(
                    pageIndex: 0,
                    png: png,
                    left: 0,
                    top: 0,
                    width: .1,
                    height: .1)
              ]),
          'damaged');
    });
    test(
        'needsPassword',
        () =>
            expectMessage(() => PdfTools.needsPassword(truncated), 'damaged'));
    test('unlock',
        () => expectMessage(() => PdfTools.unlock(truncated, 'x'), 'damaged'));
    test('cut-off encrypted PDF is damaged too', () {
      final cut =
          Uint8List.fromList(locked.sublist(0, (locked.length * 0.6).round()));
      return expectMessage(() => PdfTools.unlock(cut, 'x'), 'damaged');
    });
  });

  group('needsPassword refuses files that are not PDFs', () {
    test('JPEG renamed .pdf', () {
      final jpg =
          Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));
      return expectMessage(() => PdfTools.needsPassword(jpg), 'not a PDF');
    });
    test(
        'empty file',
        () => expectMessage(
            () => PdfTools.needsPassword(Uint8List(0)), 'not a PDF'));
  });

  group('real password protection is still recognised', () {
    test('needsPassword is true', () async {
      expect(await PdfTools.needsPassword(locked), isTrue);
    });
    test('opening asks for the password', () async {
      await expectLater(
          PdfTools.pageCount(locked),
          throwsA(isA<PdfToolException>().having(
              (e) => e.message, 'message', contains('password-protected'))));
    });
    test('wrong password says so', () async {
      await expectLater(
          PdfTools.unlock(locked, 'definitely-wrong'),
          throwsA(isA<PdfToolException>().having(
              (e) => e.message, 'message', contains("password isn't right"))));
    });
    test('unprotected PDF needs no password', () async {
      expect(await PdfTools.needsPassword(good), isFalse);
    });
  });
}
