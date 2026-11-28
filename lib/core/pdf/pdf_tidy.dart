// Document-level clean-up after PDFium has arranged the pages:
//
// * bookmarks that point at pages no longer in the file are removed (split,
//   organise), and every merged file's bookmarks are kept (merge);
// * form fields from every merged file are listed in the form (merge);
// * a PDF/A claim is removed when the result can no longer meet it (merge);
// * the file is rewritten compactly (unused objects dropped, small objects
//   packed into compressed object streams).
//
// Everything here is pure Dart (runs in a background isolate). The caller
// checks the result against the input and keeps the input if anything
// looks different.

import 'dart:convert' show latin1, utf8;
import 'dart:typed_data';

import 'pdf_objects.dart';

/// What to do besides compacting.
class TidyJob {
  /// The PDF to tidy (PDFium's output).
  final Uint8List pdf;

  /// For a merge: the original files in order (their pages appear in that
  /// order in [pdf]).
  final List<Uint8List> mergedFrom;

  /// Names of [mergedFrom] (for nothing yet; kept for messages).
  final List<String>? names;

  const TidyJob(this.pdf, {this.mergedFrom = const [], this.names});
}

/// Runs a [TidyJob]. Returns null when the file can't be handled (for
/// example encrypted or with filters we don't read); the caller then keeps
/// the original.
Uint8List? tidyPdf(TidyJob job) {
  try {
    final f = PdfFile.parse(job.pdf);
    final w = PdfRewriter(f);
    final pages = f.pageRefs();
    if (pages.isEmpty) return null;

    if (job.mergedFrom.length > 1) {
      final sources = [for (final s in job.mergedFrom) PdfFile.parse(s)];
      _mergeOutlines(w, pages, sources);
      _mergeForms(w, pages, sources);
      _dropBrokenPdfaClaim(w, sources);
    }
    _pruneOutlines(w, pages.toSet());

    final pdfa1 = _pdfaPart(w, w.trailer['Root']) == '1';
    return w.save(objectStreams: !pdfa1);
  } on PdfObjectsException {
    return null;
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------- outlines

/// The explicit destination array behind an outline item or link, or null.
List<Object?>? _destOf(
    PdfRewriter w, Map<String, Object?> item, Map<String, Object?>? catalog) {
  Object? dest = w.resolve(item['Dest']);
  if (dest == null) {
    final a = w.dict(item['A']);
    if (a == null) return null;
    if (a['S'] != const PdfName('GoTo')) return null;
    dest = w.resolve(a['D']);
  }
  return _resolveNamed(w, dest, catalog);
}

List<Object?>? _resolveNamed(
    PdfRewriter w, Object? dest, Map<String, Object?>? catalog) {
  if (dest is List<Object?>) return dest;
  if (dest is Map<String, Object?>) {
    final d = w.resolve(dest['D']);
    return d is List<Object?> ? d : null;
  }
  Object? found;
  if (dest is PdfName) {
    found = w.dict(catalog?['Dests'])?[dest.value];
  } else if (dest is PdfString) {
    final names = w.dict(catalog?['Names']);
    found = _nameTreeLookup(w, names?['Dests'], dest, 0);
  }
  if (found == null) return null;
  found = w.resolve(found);
  if (found is List<Object?>) return found;
  if (found is Map<String, Object?>) {
    final d = w.resolve(found['D']);
    return d is List<Object?> ? d : null;
  }
  return null;
}

Object? _nameTreeLookup(PdfRewriter w, Object? node, PdfString key, int depth) {
  final n = w.dict(node);
  if (n == null || depth > 32) return null;
  final names = w.array(n['Names']);
  if (names != null) {
    for (var i = 0; i + 1 < names.length; i += 2) {
      final k = w.resolve(names[i]);
      if (k is PdfString && k == key) return names[i + 1];
    }
  }
  for (final kid in w.array(n['Kids']) ?? const []) {
    final r = _nameTreeLookup(w, kid, key, depth + 1);
    if (r != null) return r;
  }
  return null;
}

/// Removes bookmarks whose page is not in [pages]. Children of a removed
/// bookmark move up to its place.
void _pruneOutlines(PdfRewriter w, Set<PdfRef> pages) {
  final rootRef = w.trailer['Root'];
  final catalog = w.dict(rootRef);
  if (catalog == null || rootRef is! PdfRef) return;
  final outRef = catalog['Outlines'];
  final outlines = w.dict(outRef);
  if (outlines == null || outRef is! PdfRef) return;

  var changed = false;
  final seen = <int>{};

  bool alive(Map<String, Object?> item) {
    final dest = _destOf(w, item, catalog);
    if (dest == null) {
      // No in-document destination (for example a web link, or nothing):
      // keep unless it is a GoTo whose target is gone.
      final hasGoTo = item['Dest'] != null ||
          w.dict(item['A'])?['S'] == const PdfName('GoTo');
      return !hasGoTo;
    }
    if (dest.isEmpty) return false;
    final page = dest.first;
    if (page is PdfRef) return pages.contains(page) && w.get(page.num) != null;
    return true; // page number (remote-style) – leave alone
  }

  /// Returns the kept items for a list starting at [first].
  List<PdfRef> walk(Object? first) {
    final kept = <PdfRef>[];
    var cur = first;
    var guard = 0;
    while (cur is PdfRef && seen.add(cur.num) && guard++ < 100000) {
      final item = w.dict(cur);
      if (item == null) break;
      final kids = walk(item['First']);
      if (alive(item)) {
        kept.add(cur);
        _relink(w, cur, kids);
      } else {
        changed = true;
        kept.addAll(kids);
      }
      cur = item['Next'];
    }
    return kept;
  }

  final top = walk(outlines['First']);
  if (!changed) return;
  if (top.isEmpty) {
    final c = Map<String, Object?>.of(catalog)..remove('Outlines');
    if (c['PageMode'] == const PdfName('UseOutlines')) c.remove('PageMode');
    w.replace(rootRef, c);
    return;
  }
  _relink(w, outRef, top, isRoot: true);
}

/// Sets [parent]'s children to [kids] (fixing First/Last/Next/Prev/Parent
/// and Count).
void _relink(PdfRewriter w, PdfRef parent, List<PdfRef> kids,
    {bool isRoot = false}) {
  final p = Map<String, Object?>.of(w.dict(parent)!);
  for (var i = 0; i < kids.length; i++) {
    final k = Map<String, Object?>.of(w.dict(kids[i])!);
    k['Parent'] = parent;
    if (i > 0) {
      k['Prev'] = kids[i - 1];
    } else {
      k.remove('Prev');
    }
    if (i + 1 < kids.length) {
      k['Next'] = kids[i + 1];
    } else {
      k.remove('Next');
    }
    w.replace(kids[i], k);
  }
  if (kids.isEmpty) {
    p
      ..remove('First')
      ..remove('Last')
      ..remove('Count');
  } else {
    p['First'] = kids.first;
    p['Last'] = kids.last;
    final visible = _visibleCount(w, kids);
    final old = w.resolve(p['Count']);
    final closed = !isRoot && old is int && old < 0;
    p['Count'] = closed ? -kids.length : visible;
  }
  w.replace(parent, p);
}

int _visibleCount(PdfRewriter w, List<PdfRef> kids) {
  var n = 0;
  for (final k in kids) {
    n++;
    final d = w.dict(k);
    final c = w.resolve(d?['Count']);
    if (c is int && c > 0) n += c;
  }
  return n;
}

/// Adds the bookmarks of the 2nd and later merged files (PDFium keeps only
/// the first file's), pointing at their pages in the merged file.
void _mergeOutlines(
    PdfRewriter w, List<PdfRef> outPages, List<PdfFile> sources) {
  final rootRef = w.trailer['Root'];
  final catalog = w.dict(rootRef);
  if (catalog == null || rootRef is! PdfRef) return;

  // Page of source k, index i → page in the merged file.
  var offset = sources.first.pageRefs().length;
  final newTop = <PdfRef>[];
  for (var k = 1; k < sources.length; k++) {
    final s = sources[k];
    final srcPages = s.pageRefs();
    final pageMap = <int, PdfRef>{};
    for (var i = 0; i < srcPages.length && offset + i < outPages.length; i++) {
      pageMap[srcPages[i].num] = outPages[offset + i];
    }
    offset += srcPages.length;
    final sCat = s.catalog;
    final sOut = s.dict(sCat?['Outlines']);
    if (sOut == null) continue;
    final importMap = <int, PdfRef>{};
    newTop.addAll(
        _copyItems(w, s, sCat, sOut['First'], pageMap, importMap, <int>{}));
  }
  if (newTop.isEmpty) return;

  final current = catalog['Outlines'];
  final existing = <PdfRef>[];
  final PdfRef outRef;
  if (current is PdfRef && w.dict(current) != null) {
    outRef = current;
    var cur = w.dict(outRef)!['First'];
    final seen = <int>{};
    while (cur is PdfRef && seen.add(cur.num)) {
      existing.add(cur);
      cur = w.dict(cur)?['Next'];
    }
  } else {
    outRef = w.add(<String, Object?>{'Type': const PdfName('Outlines')});
    w.replace(rootRef, {...catalog, 'Outlines': outRef});
  }
  _relink(w, outRef, [...existing, ...newTop], isRoot: true);
}

/// Copies a list of bookmark items from [s] into [w]; returns the new refs.
List<PdfRef> _copyItems(
  PdfRewriter w,
  PdfFile s,
  Map<String, Object?>? sCat,
  Object? first,
  Map<int, PdfRef> pageMap,
  Map<int, PdfRef> importMap,
  Set<int> seen,
) {
  final out = <PdfRef>[];
  var cur = first;
  while (cur is PdfRef && seen.add(cur.num)) {
    final item = s.dict(cur);
    if (item == null) break;
    final kids =
        _copyItems(w, s, sCat, item['First'], pageMap, importMap, seen);
    final copy = <String, Object?>{};
    final title = s.resolve(item['Title']);
    if (title is PdfString) copy['Title'] = title;
    for (final key in const ['C', 'F']) {
      final v = s.resolve(item[key]);
      if (v != null) copy[key] = w.importValue(s, v, importMap);
    }
    var ok = true;
    final hasGoTo = item['Dest'] != null ||
        s.dict(item['A'])?['S'] == const PdfName('GoTo');
    if (hasGoTo) {
      final dest = _sourceDest(s, item, sCat);
      final page = dest == null || dest.isEmpty ? null : dest.first;
      final mapped = page is PdfRef ? pageMap[page.num] : null;
      if (mapped == null) {
        ok = false;
      } else {
        copy['Dest'] = [
          mapped,
          for (final v in dest!.skip(1))
            w.importValue(s, s.resolve(v), importMap)
        ];
      }
    } else if (item['A'] != null) {
      copy['A'] = w.importValue(s, item['A'], importMap);
    }
    if (ok) {
      final c = s.resolve(item['Count']);
      if (c is int && c < 0) copy['Count'] = -1; // closed; fixed by _relink
      final ref = w.add(copy);
      _relink(w, ref, kids);
      out.add(ref);
    } else {
      out.addAll(kids);
    }
    cur = item['Next'];
  }
  return out;
}

List<Object?>? _sourceDest(
    PdfFile s, Map<String, Object?> item, Map<String, Object?>? cat) {
  Object? dest = s.resolve(item['Dest']);
  if (dest == null) {
    final a = s.dict(item['A']);
    if (a?['S'] != const PdfName('GoTo')) return null;
    dest = s.resolve(a!['D']);
  }
  if (dest is List<Object?>) return dest;
  if (dest is Map<String, Object?>) {
    final d = s.resolve(dest['D']);
    return d is List<Object?> ? d : null;
  }
  Object? found;
  if (dest is PdfName) {
    found = s.dict(cat?['Dests'])?[dest.value];
  } else if (dest is PdfString) {
    found = _srcNameTree(s, s.dict(cat?['Names'])?['Dests'], dest, 0);
  }
  found = s.resolve(found);
  if (found is List<Object?>) return found;
  if (found is Map<String, Object?>) {
    final d = s.resolve(found['D']);
    return d is List<Object?> ? d : null;
  }
  return null;
}

Object? _srcNameTree(PdfFile s, Object? node, PdfString key, int depth) {
  final n = s.dict(node);
  if (n == null || depth > 32) return null;
  final names = s.array(n['Names']);
  if (names != null) {
    for (var i = 0; i + 1 < names.length; i += 2) {
      final k = s.resolve(names[i]);
      if (k is PdfString && k == key) return names[i + 1];
    }
  }
  for (final kid in s.array(n['Kids']) ?? const []) {
    final r = _srcNameTree(s, kid, key, depth + 1);
    if (r != null) return r;
  }
  return null;
}

// ------------------------------------------------------------------ forms

/// Lists every form field found on the pages in the AcroForm (PDFium copies
/// the 2nd and later files' fields onto their pages but not into the form).
/// Fields with clashing names are renamed so they stay independent.
void _mergeForms(PdfRewriter w, List<PdfRef> pages, List<PdfFile> sources) {
  final rootRef = w.trailer['Root'];
  final catalog = w.dict(rootRef);
  if (catalog == null || rootRef is! PdfRef) return;

  final roots = <PdfRef>[];
  final rootSet = <int>{};
  for (final p in pages) {
    final page = w.dict(p);
    for (final a in w.array(page?['Annots']) ?? const []) {
      if (a is! PdfRef) continue;
      final annot = w.dict(a);
      if (annot == null) continue;
      final isField = annot['Subtype'] == const PdfName('Widget') ||
          annot['FT'] != null ||
          annot['Parent'] != null;
      if (!isField) continue;
      var top = a;
      final seen = <int>{a.num};
      while (true) {
        final parent = w.dict(top)?['Parent'];
        if (parent is! PdfRef || !seen.add(parent.num)) break;
        if (w.dict(parent) == null) break;
        top = parent;
      }
      // A bare widget without a field name or type isn't a field.
      final t = w.dict(top)!;
      if (t['FT'] == null && t['T'] == null && t['Kids'] == null) continue;
      if (rootSet.add(top.num)) roots.add(top);
    }
  }
  if (roots.isEmpty) return;

  final acroRef = catalog['AcroForm'];
  final acro = Map<String, Object?>.of(w.dict(acroRef) ?? {});
  final listed = <PdfRef>[
    for (final f in w.array(acro['Fields']) ?? const [])
      if (f is PdfRef) f
  ];
  final listedSet = {for (final f in listed) f.num};
  final missing = [
    for (final r in roots)
      if (!listedSet.contains(r.num)) r
  ];
  if (missing.isEmpty) return;

  // Rename clashing top-level names.
  final names = <String>{
    for (final f in listed) _fieldName(w, f) ?? '',
  }..remove('');
  for (final m in missing) {
    final name = _fieldName(w, m);
    if (name == null) continue;
    if (names.add(name)) continue;
    var i = 2;
    while (names.contains('$name ($i)')) {
      i++;
    }
    final renamed = '$name ($i)';
    names.add(renamed);
    w.replace(m, {...w.dict(m)!, 'T': PdfString.fromText(renamed)});
  }

  acro['Fields'] = [...listed, ...missing];

  // Default resources: add fonts the later files' fields name in /DA.
  final dr = Map<String, Object?>.of(w.dict(acro['DR']) ?? {});
  final fonts = Map<String, Object?>.of(w.dict(dr['Font']) ?? {});
  for (final s in sources.skip(1)) {
    final sAcro = s.dict(s.catalog?['AcroForm']);
    final sFonts = s.dict(s.dict(sAcro?['DR'])?['Font']);
    if (sFonts == null) continue;
    final map = <int, PdfRef>{};
    for (final e in sFonts.entries) {
      if (fonts.containsKey(e.key)) continue;
      fonts[e.key] = w.importValue(s, e.value, map);
    }
    if (acro['DA'] == null && sAcro?['DA'] != null) {
      acro['DA'] = s.resolve(sAcro!['DA']);
    }
  }
  if (fonts.isNotEmpty) {
    dr['Font'] = fonts;
    acro['DR'] = dr;
  }

  if (acroRef is PdfRef) {
    w.replace(acroRef, acro);
  } else {
    w.replace(rootRef, {...catalog, 'AcroForm': w.add(acro)});
  }
}

String? _fieldName(PdfRewriter w, PdfRef field) {
  final t = w.resolve(w.dict(field)?['T']);
  return t is PdfString ? t.text : null;
}

// ------------------------------------------------------------------ PDF/A

final _pdfaPartRe = RegExp(
    r'''pdfaid:part\s*(?:=\s*["'](\d)["']|>\s*(\d)\s*<)''',
    caseSensitive: false);

String? _xmpOf(Object? Function(Object?) resolve, Object? catalog) {
  final c = resolve(catalog);
  if (c is! Map<String, Object?>) return null;
  final m = resolve(c['Metadata']);
  if (m is! PdfStream) return null;
  try {
    final data = m.dict['Filter'] == null ? m.raw : decodePdfStream(m, resolve);
    return utf8.decode(data, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

String? _pdfaPart(PdfRewriter w, Object? catalog) {
  final xmp = _xmpOf(w.resolve, catalog);
  if (xmp == null) return null;
  final m = _pdfaPartRe.firstMatch(xmp);
  return m == null ? null : (m.group(1) ?? m.group(2));
}

/// A merge of files that don't all claim the same PDF/A part can't be
/// assumed to conform: remove the claim the first file brought along.
void _dropBrokenPdfaClaim(PdfRewriter w, List<PdfFile> sources) {
  final mine = _pdfaPart(w, w.trailer['Root']);
  if (mine == null) return;
  final parts = [
    for (final s in sources)
      () {
        final xmp = _xmpOf(s.resolve, s.trailer['Root']);
        final m = xmp == null ? null : _pdfaPartRe.firstMatch(xmp);
        return m == null ? null : (m.group(1) ?? m.group(2));
      }()
  ];
  if (parts.every((p) => p == mine)) return;

  final catalog = w.dict(w.trailer['Root'])!;
  final metaRef = catalog['Metadata'];
  final xmp = _xmpOf(w.resolve, w.trailer['Root'])!;
  final cleaned = xmp
      .replaceAll(
          RegExp(
              r'''\s*pdfaid:(part|conformance|amd|rev)\s*=\s*(?:"[^"]*"|'[^']*')'''),
          '')
      .replaceAll(
          RegExp(r'<pdfaid:(part|conformance|amd|rev)>[^<]*</pdfaid:\1>\s*'),
          '');
  final meta = w.resolve(metaRef);
  if (meta is! PdfStream || metaRef is! PdfRef) return;
  final d = Map<String, Object?>.of(meta.dict)
    ..remove('Filter')
    ..remove('DecodeParms');
  w.replace(metaRef, PdfStream(d, Uint8List.fromList(utf8.encode(cleaned))));
}

const _inlineKeys = {
  'BPC': 'BitsPerComponent',
  'CS': 'ColorSpace',
  'D': 'Decode',
  'DP': 'DecodeParms',
  'F': 'Filter',
  'H': 'Height',
  'IM': 'ImageMask',
  'I': 'Interpolate',
  'W': 'Width',
};

const _inlineNames = {
  'G': 'DeviceGray',
  'RGB': 'DeviceRGB',
  'CMYK': 'DeviceCMYK',
  'I': 'Indexed',
  'AHx': 'ASCIIHexDecode',
  'A85': 'ASCII85Decode',
  'LZW': 'LZWDecode',
  'Fl': 'FlateDecode',
  'RL': 'RunLengthDecode',
  'CCF': 'CCITTFaxDecode',
  'DCT': 'DCTDecode',
};

Object? _expandInline(Object? v) {
  if (v is PdfName) {
    final full = _inlineNames[v.value];
    return full == null ? v : PdfName(full);
  }
  if (v is List<Object?>) return [for (final x in v) _expandInline(x)];
  return v;
}

/// The /Resources a page uses (its own, or inherited from the page tree).
Object? _pageResources(PdfRewriter w, PdfRef page) {
  Object? node = page;
  final seen = <int>{};
  while (node is PdfRef && seen.add(node.num)) {
    final d = w.dict(node);
    if (d == null) return null;
    if (d['Resources'] != null) return d['Resources'];
    node = d['Parent'];
  }
  return null;
}

/// Moves large inline images (stored inside a page's drawing instructions)
/// out into ordinary image objects drawn with "Do". What's drawn is the
/// same; the pictures can then be shrunk like any other. Returns null when
/// there is nothing to move or the file can't be handled.
Uint8List? moveInlineImagesOut(Uint8List pdf, {int minBytes = 8192}) {
  try {
    final f = PdfFile.parse(pdf);
    final w = PdfRewriter(f);
    var moved = 0;
    for (final page in f.pageRefs()) {
      final pd = w.dict(page);
      if (pd == null) continue;
      final contents = pd['Contents'];
      final resolved = w.resolve(contents);
      final refs = <PdfRef>[
        if (contents is PdfRef && resolved is PdfStream) contents,
        if (resolved is List)
          for (final c in resolved)
            if (c is PdfRef) c,
      ];
      final newXObjects = <String, Object?>{};
      Map<String, Object?>? colorSpaces;
      for (final ref in refs) {
        final s = w.resolve(ref);
        if (s is! PdfStream) continue;
        Uint8List content;
        try {
          content = decodePdfStream(s, w.resolve);
        } catch (_) {
          continue;
        }
        final found = [
          for (final im in findInlineImages(content))
            if (im.data.length >= minBytes) im
        ];
        if (found.isEmpty) continue;
        colorSpaces ??= w.dict(w.dict(_pageResources(w, page))?['ColorSpace']);
        final out = BytesBuilder(copy: false);
        var at = 0;
        for (final im in found) {
          final d = <String, Object?>{
            'Type': const PdfName('XObject'),
            'Subtype': const PdfName('Image'),
          };
          for (final e in im.dict.entries) {
            final key = _inlineKeys[e.key] ?? e.key;
            if (key == 'L' || key == 'Length') continue;
            var v = _expandInline(e.value);
            // A colour space named in the page resources.
            if (key == 'ColorSpace' &&
                v is PdfName &&
                !v.value.startsWith('Device') &&
                v.value != 'Indexed') {
              v = colorSpaces?[v.value] ?? v;
            }
            d[key] = v;
          }
          final name = 'SnapInl${moved++}';
          newXObjects[name] = w.add(PdfStream(d, im.data));
          out.add(content.sublist(at, im.start));
          out.add(latin1.encode('/$name Do'));
          at = im.end;
        }
        out.add(content.sublist(at));
        w.replace(
            ref,
            PdfStream({'Filter': const PdfName('FlateDecode')},
                deflate(out.takeBytes())));
      }
      if (newXObjects.isEmpty) continue;
      // Add the new pictures to this page's resources (a private copy, so
      // other pages sharing the resources are unaffected).
      final res =
          Map<String, Object?>.of(w.dict(_pageResources(w, page)) ?? {});
      res['XObject'] = {...?w.dict(res['XObject']), ...newXObjects};
      w.replace(page, {...w.dict(page)!, 'Resources': res});
    }
    if (moved == 0) return null;
    return saveCompact(w);
  } catch (_) {
    return null;
  }
}

/// Writes [w] compactly: object streams, except for PDF/A-1 files (which
/// don't allow them) or when [classic] asks for a classic xref table.
Uint8List saveCompact(PdfRewriter w, {bool classic = false}) =>
    w.save(objectStreams: !classic && _pdfaPart(w, w.trailer['Root']) != '1');

/// Debug helper: the XMP packet of [pdf], if any.
String? xmpOfPdf(Uint8List pdf) {
  try {
    final f = PdfFile.parse(pdf);
    return _xmpOf(f.resolve, f.trailer['Root']);
  } catch (_) {
    return null;
  }
}

/// Number of entries in the AcroForm field list of [pdf].
int formFieldCount(Uint8List pdf) {
  try {
    final f = PdfFile.parse(pdf);
    return f.array(f.dict(f.catalog?['AcroForm'])?['Fields'])?.length ?? 0;
  } catch (_) {
    return 0;
  }
}

/// Bookmark titles of [pdf] (depth-first).
List<String> outlineTitles(Uint8List pdf) {
  final out = <String>[];
  try {
    final f = PdfFile.parse(pdf);
    final seen = <int>{};
    void walk(Object? first) {
      var cur = first;
      while (cur is PdfRef && seen.add(cur.num)) {
        final d = f.dict(cur);
        if (d == null) break;
        final t = f.resolve(d['Title']);
        out.add(t is PdfString ? t.text : '');
        walk(d['First']);
        cur = d['Next'];
      }
    }

    walk(f.dict(f.catalog?['Outlines'])?['First']);
  } catch (_) {}
  return out;
}

String latin1Text(Uint8List b) => latin1.decode(b, allowInvalid: true);
