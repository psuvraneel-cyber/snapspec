// Draws new things on top of existing pages (watermark text, page numbers,
// Fill & sign stamps) without touching the pages' own drawing: each page
// gets its old content wrapped in q … Q plus one more content stream with
// the overlay. Nothing on the page is redrawn, so text stays selectable and
// every kind of content (including inline images) is kept exactly.

import 'dart:convert' show latin1;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:image/image.dart' as img;

import 'pdf_objects.dart';
import 'pdf_tidy.dart' show saveCompact;

/// Text drawn with a standard PDF font (no font embedding needed).
class OverlayText {
  /// 0-based page index.
  final int page;
  final String text;

  /// 'Helvetica' or 'Helvetica-Bold'.
  final String font;
  final double size;

  /// Grey level 0 (black) .. 1 (white).
  final double grey;

  /// 0..1.
  final double opacity;

  /// Matrix from text space (baseline origin at 0,0) to the page as shown
  /// (origin bottom-left, rotation already applied by the viewer).
  final List<double> matrix;

  const OverlayText({
    required this.page,
    required this.text,
    required this.font,
    required this.size,
    required this.matrix,
    this.grey = 0,
    this.opacity = 1,
  });
}

/// A picture (with transparency) placed on a page.
class OverlayImage {
  final int page;

  /// PNG bytes (alpha kept).
  final Uint8List png;

  /// Fractions (0..1) of the page as shown; top-left origin.
  final double left, top, width, height;

  const OverlayImage({
    required this.page,
    required this.png,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });
}

/// Visible page box and rotation of every page.
class PageGeometry {
  final double left, bottom, width, height;
  final int quarterTurns;
  const PageGeometry(
      this.left, this.bottom, this.width, this.height, this.quarterTurns);

  /// Size as shown (after /Rotate).
  double get shownWidth => quarterTurns.isOdd ? height : width;
  double get shownHeight => quarterTurns.isOdd ? width : height;

  /// Maps "as shown" coordinates to page space.
  List<double> get shownToPage => switch (quarterTurns) {
        1 => [0, 1, -1, 0, left + width, bottom],
        2 => [-1, 0, 0, -1, left + width, bottom + height],
        3 => [0, -1, 1, 0, left, bottom + height],
        _ => [1, 0, 0, 1, left, bottom],
      };
}

/// [m1] applied first, then [m2].
List<double> mulMatrix(List<double> m1, List<double> m2) => [
      m1[0] * m2[0] + m1[1] * m2[2],
      m1[0] * m2[1] + m1[1] * m2[3],
      m1[2] * m2[0] + m1[3] * m2[2],
      m1[2] * m2[1] + m1[3] * m2[3],
      m1[4] * m2[0] + m1[5] * m2[2] + m2[4],
      m1[4] * m2[1] + m1[5] * m2[3] + m2[5],
    ];

Object? _inherited(PdfFile f, PdfRef page, String key) {
  Object? node = page;
  final seen = <int>{};
  while (node is PdfRef && seen.add(node.num)) {
    final d = f.dict(node);
    if (d == null) return null;
    if (d[key] != null) return f.resolve(d[key]);
    node = d['Parent'];
  }
  return null;
}

List<double>? _box(Object? v) {
  if (v is! List || v.length != 4) return null;
  final n = [for (final x in v) x is num ? x.toDouble() : null];
  if (n.contains(null)) return null;
  return [
    math.min(n[0]!, n[2]!),
    math.min(n[1]!, n[3]!),
    math.max(n[0]!, n[2]!),
    math.max(n[1]!, n[3]!),
  ];
}

/// Page boxes and rotation, as a viewer shows them.
List<PageGeometry> pageGeometry(PdfFile f) => [
      for (final page in f.pageRefs())
        () {
          final media =
              _box(_inherited(f, page, 'MediaBox')) ?? [0, 0, 612, 792];
          final crop = _box(_inherited(f, page, 'CropBox')) ?? media;
          final l = math.max(media[0], crop[0]),
              b = math.max(media[1], crop[1]);
          final r = math.min(media[2], crop[2]),
              t = math.min(media[3], crop[3]);
          final rot = _inherited(f, page, 'Rotate');
          final turns = ((rot is num ? rot.toInt() : 0) ~/ 90) % 4;
          return PageGeometry(l, b, math.max(1, r - l), math.max(1, t - b),
              turns < 0 ? turns + 4 : turns);
        }()
    ];

/// Windows-1252 bytes for 0x80..0x9F (what WinAnsiEncoding uses there).
const _cp1252High = {
  0x20AC: 0x80,
  0x201A: 0x82,
  0x0192: 0x83,
  0x201E: 0x84,
  0x2026: 0x85,
  0x2020: 0x86,
  0x2021: 0x87,
  0x02C6: 0x88,
  0x2030: 0x89,
  0x0160: 0x8A,
  0x2039: 0x8B,
  0x0152: 0x8C,
  0x017D: 0x8E,
  0x2018: 0x91,
  0x2019: 0x92,
  0x201C: 0x93,
  0x201D: 0x94,
  0x2022: 0x95,
  0x2013: 0x96,
  0x2014: 0x97,
  0x02DC: 0x98,
  0x2122: 0x99,
  0x0161: 0x9A,
  0x203A: 0x9B,
  0x0153: 0x9C,
  0x017E: 0x9E,
  0x0178: 0x9F,
};

Uint8List winAnsi(String s) => Uint8List.fromList([
      for (final r in s.runes)
        r < 0x80 || (r >= 0xA0 && r <= 0xFF) ? r : (_cp1252High[r] ?? 0x3F)
    ]);

String _n(double v) {
  if (v.isNaN || v.isInfinite) return '0';
  if (v == v.roundToDouble() && v.abs() < 1e9) return v.round().toString();
  var s = v.toStringAsFixed(5);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s == '-0' ? '0' : s;
}

String _cm(List<double> m) => '${m.map(_n).join(' ')} cm';

/// Adds [texts] and [images] on top of their pages. Returns null when the
/// file can't be handled here (encrypted, unreadable); callers then use
/// another way.
Uint8List? addOverlays(Uint8List pdf,
    {List<OverlayText> texts = const [],
    List<OverlayImage> images = const []}) {
  try {
    final f = PdfFile.parse(pdf);
    final w = PdfRewriter(f);
    final pages = f.pageRefs();
    final geo = pageGeometry(f);
    final fonts = <String, PdfRef>{};
    // The same picture on many pages (a watermark) is stored once.
    final pictures = <String, PdfRef>{};
    final states = <String, PdfRef>{};

    PdfRef fontRef(String base) => fonts.putIfAbsent(
        base,
        () => w.add({
              'Type': const PdfName('Font'),
              'Subtype': const PdfName('Type1'),
              'BaseFont': PdfName(base),
              'Encoding': const PdfName('WinAnsiEncoding'),
            }));
    PdfRef stateRef(double a) {
      final key = a.toStringAsFixed(3);
      return states.putIfAbsent(
          key,
          () => w.add({
                'Type': const PdfName('ExtGState'),
                'ca': a,
                'CA': a,
              }));
    }

    final byPage = <int, (List<OverlayText>, List<OverlayImage>)>{};
    for (final t in texts) {
      byPage.putIfAbsent(t.page, () => ([], [])).$1.add(t);
    }
    for (final im in images) {
      byPage.putIfAbsent(im.page, () => ([], [])).$2.add(im);
    }

    for (final e in byPage.entries) {
      if (e.key < 0 || e.key >= pages.length) return null;
      final page = pages[e.key];
      final g = geo[e.key];
      final toPage = g.shownToPage;
      final res = Map<String, Object?>.of(
          f.dict(_inherited(f, page, 'Resources')) ?? <String, Object?>{});
      final fontRes = Map<String, Object?>.of(f.dict(res['Font']) ?? {});
      final gsRes = Map<String, Object?>.of(f.dict(res['ExtGState']) ?? {});
      final xRes = Map<String, Object?>.of(f.dict(res['XObject']) ?? {});
      String unique(Map<String, Object?> m, String base) {
        var i = 0;
        while (m.containsKey('$base$i')) {
          i++;
        }
        return '$base$i';
      }

      final ops = StringBuffer('Q\n');
      final body = BytesBuilder(copy: false);

      for (final im in e.value.$2) {
        final key = md5.convert(im.png).toString();
        var picture = pictures[key];
        if (picture == null) {
          final decoded = img.decodePng(im.png);
          if (decoded == null) continue;
          final rgba =
              decoded.convert(format: img.Format.uint8, numChannels: 4);
          final iw = rgba.width, ih = rgba.height;
          final px = rgba.toUint8List();
          final rgb = Uint8List(iw * ih * 3), alpha = Uint8List(iw * ih);
          var opaque = true;
          for (var i = 0, j = 0; i < iw * ih; i++, j += 4) {
            rgb[i * 3] = px[j];
            rgb[i * 3 + 1] = px[j + 1];
            rgb[i * 3 + 2] = px[j + 2];
            alpha[i] = px[j + 3];
            if (px[j + 3] != 255) opaque = false;
          }
          final dict = <String, Object?>{
            'Type': const PdfName('XObject'),
            'Subtype': const PdfName('Image'),
            'Width': iw,
            'Height': ih,
            'ColorSpace': const PdfName('DeviceRGB'),
            'BitsPerComponent': 8,
            'Filter': const PdfName('FlateDecode'),
          };
          if (!opaque) {
            dict['SMask'] = w.add(PdfStream({
              'Type': const PdfName('XObject'),
              'Subtype': const PdfName('Image'),
              'Width': iw,
              'Height': ih,
              'ColorSpace': const PdfName('DeviceGray'),
              'BitsPerComponent': 8,
              'Filter': const PdfName('FlateDecode'),
            }, deflate(alpha)));
          }
          picture = pictures[key] = w.add(PdfStream(dict, deflate(rgb)));
        }
        final name = xRes.entries
                .where((x) => x.value == picture)
                .map((x) => x.key)
                .firstOrNull ??
            unique(xRes, 'SnapIm');
        xRes[name] = picture;
        final dw = g.shownWidth, dh = g.shownHeight;
        final place = [
          im.width * dw,
          0.0,
          0.0,
          im.height * dh,
          im.left * dw,
          dh - (im.top + im.height) * dh,
        ];
        ops.write('q ${_cm(mulMatrix(place, toPage))} /$name Do Q\n');
      }

      body.add(latin1.encode(ops.toString()));
      for (final t in e.value.$1) {
        final fname = fontRes.entries
                .where((x) => x.value == fontRef(t.font))
                .map((x) => x.key)
                .firstOrNull ??
            () {
              final n = unique(fontRes, 'SnapF');
              fontRes[n] = fontRef(t.font);
              return n;
            }();
        final gs = gsRes.entries
                .where((x) => x.value == stateRef(t.opacity))
                .map((x) => x.key)
                .firstOrNull ??
            () {
              final n = unique(gsRes, 'SnapGS');
              gsRes[n] = stateRef(t.opacity);
              return n;
            }();
        final m = mulMatrix(t.matrix, toPage);
        body.add(latin1.encode('q /$gs gs ${_n(t.grey)} g ${_cm(m)} '
            'BT /$fname ${_n(t.size)} Tf 0 0 Td '));
        // Literal string with escapes.
        body.addByte(0x28);
        for (final c in winAnsi(t.text)) {
          if (c == 0x28 || c == 0x29 || c == 0x5C) body.addByte(0x5C);
          body.addByte(c);
        }
        body.add(latin1.encode(') Tj ET Q\n'));
      }

      if (fontRes.isNotEmpty) res['Font'] = fontRes;
      if (gsRes.isNotEmpty) res['ExtGState'] = gsRes;
      if (xRes.isNotEmpty) res['XObject'] = xRes;

      final pd = Map<String, Object?>.of(w.dict(page)!);
      final old = pd['Contents'];
      final oldList = old is PdfRef && f.resolve(old) is List
          ? f.array(old)!
          : (old is List ? old : (old == null ? const [] : [old]));
      final open = w.add(PdfStream({}, Uint8List.fromList('q\n'.codeUnits)));
      final close = w.add(PdfStream(
          {'Filter': const PdfName('FlateDecode')}, deflate(body.takeBytes())));
      pd['Contents'] = [open, ...oldList, close];
      pd['Resources'] = res;
      w.replace(page, pd);
    }
    return saveCompact(w);
  } catch (_) {
    return null;
  }
}
