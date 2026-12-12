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

import 'package:crypto/crypto.dart' show md5;

import 'pdf_objects.dart';

/// What to do besides compacting.
class TidyJob {
  /// The PDF to tidy (PDFium's output).
  final Uint8List pdf;

  /// For a merge: the original files in order (their pages appear in that
  /// order in [pdf]).
  final List<Uint8List> mergedFrom;

  /// Known page counts for [mergedFrom] (keeps offsets right even when a
  /// source file has owner-only encryption that stops COS parsing).
  final List<int> mergedPageCounts;

  /// Names of [mergedFrom] (for nothing yet; kept for messages).
  final List<String>? names;

  const TidyJob(this.pdf,
      {this.mergedFrom = const [],
      this.mergedPageCounts = const [],
      this.names});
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
      PdfFile? tryParse(Uint8List b) {
        try {
          return PdfFile.parse(b);
        } catch (_) {
          return null;
        }
      }

      final sources = [for (final s in job.mergedFrom) tryParse(s)];
      final counts = [
        for (var i = 0; i < sources.length; i++)
          sources[i]?.pageRefs().length ??
              (i < job.mergedPageCounts.length ? job.mergedPageCounts[i] : 0),
      ];
      _mergeOutlines(w, pages, sources, counts);
      _mergeForms(w, pages, sources);
      _dropBrokenPdfaClaim(w, sources);
    }
    final keptPages = pages.toSet();
    _pruneOutlines(w, keptPages);
    _pruneOrphanedCatalogRefs(w, pages, keptPages);
    _deduplicateStreams(w);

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

/// Prunes OpenAction, named destinations, and orphan AcroForm fields pointing
/// outside [keptPages] (common leftovers after Split / Organise).
void _pruneOrphanedCatalogRefs(
    PdfRewriter w, List<PdfRef> pages, Set<PdfRef> keptPages) {
  final rootRef = w.trailer['Root'];
  final oldCatalog = w.dict(rootRef);
  if (rootRef is! PdfRef || oldCatalog == null) return;
  final catalog = Map<String, Object?>.of(oldCatalog);
  var catChanged = false;

  bool destKept(Object? destVal) {
    final resolved = w.resolve(destVal);
    List<Object?>? arr;
    if (resolved is List<Object?>) {
      arr = resolved;
    } else if (resolved is Map<String, Object?>) {
      if (resolved.containsKey('S') && resolved['S'] != const PdfName('GoTo')) {
        return true; // URI / Launch / JS action left intact
      }
      arr = _resolveNamed(w, resolved['D'] ?? resolved, catalog);
    }
    if (arr == null || arr.isEmpty) return true;
    final p = arr.first;
    return p is! PdfRef || keptPages.contains(p);
  }

  final openAction = catalog['OpenAction'];
  if (openAction != null && !destKept(openAction)) {
    catalog.remove('OpenAction');
    catChanged = true;
  }

  final destsRef = catalog['Dests'];
  final oldDests = w.dict(destsRef);
  if (oldDests != null) {
    final keptDests = <String, Object?>{
      for (final e in oldDests.entries)
        if (destKept(e.value)) e.key: e.value,
    };
    if (keptDests.length != oldDests.length) {
      if (keptDests.isEmpty) {
        catalog.remove('Dests');
        catChanged = true;
      } else if (destsRef is PdfRef) {
        w.replace(destsRef, keptDests);
      } else {
        catalog['Dests'] = keptDests;
        catChanged = true;
      }
    }
  }

  final namesRef = catalog['Names'];
  final oldNames = w.dict(namesRef);
  if (oldNames != null && oldNames['Dests'] != null) {
    Object? pruneTree(Object? node, int depth) {
      if (depth > 32) return node;
      final nRef = node is PdfRef ? node : null;
      final d = w.dict(node);
      if (d == null) return null;
      final pairs = w.array(d['Names']);
      if (pairs != null) {
        final kept = <Object?>[];
        for (var i = 0; i + 1 < pairs.length; i += 2) {
          if (destKept(pairs[i + 1])) {
            kept
              ..add(pairs[i])
              ..add(pairs[i + 1]);
          }
        }
        if (kept.length == pairs.length) return node;
        if (kept.isEmpty) return null;
        final updated = <String, Object?>{...d, 'Names': kept};
        if (nRef != null) {
          w.replace(nRef, updated);
          return nRef;
        }
        return updated;
      }
      final kids = w.array(d['Kids']);
      if (kids != null) {
        final keptKids = <Object?>[];
        var diff = false;
        for (final k in kids) {
          final p = pruneTree(k, depth + 1);
          if (p == null) {
            diff = true;
          } else {
            if (!identical(p, k)) diff = true;
            keptKids.add(p);
          }
        }
        if (!diff) return node;
        if (keptKids.isEmpty) return null;
        final updated = <String, Object?>{...d, 'Kids': keptKids};
        if (nRef != null) {
          w.replace(nRef, updated);
          return nRef;
        }
        return updated;
      }
      return node;
    }

    final pruned = pruneTree(oldNames['Dests'], 0);
    if (pruned == null) {
      final names = Map<String, Object?>.of(oldNames)..remove('Dests');
      if (names.isEmpty) {
        catalog.remove('Names');
        catChanged = true;
      } else if (namesRef is PdfRef) {
        w.replace(namesRef, names);
      } else {
        catalog['Names'] = names;
        catChanged = true;
      }
    } else if (!identical(pruned, oldNames['Dests'])) {
      final names = Map<String, Object?>.of(oldNames)..['Dests'] = pruned;
      if (namesRef is PdfRef) {
        w.replace(namesRef, names);
      } else {
        catalog['Names'] = names;
        catChanged = true;
      }
    }
  }

  // Prune /AcroForm fields whose widgets were on deleted pages.
  final acroRef = catalog['AcroForm'];
  final oldAcro = w.dict(acroRef);
  final fields = w.array(oldAcro?['Fields']);
  if (oldAcro != null && fields != null && fields.isNotEmpty) {
    final liveAnnots = <int>{};
    for (final p in pages) {
      for (final a in w.array(w.dict(p)?['Annots']) ?? const []) {
        if (a is PdfRef) liveAnnots.add(a.num);
      }
    }
    bool keepField(PdfRef ref, int depth) {
      if (depth > 24) return true;
      final fd = w.dict(ref);
      if (fd == null) return false;
      final kids = w.array(fd['Kids']);
      if (kids == null || kids.isEmpty) {
        final pageRef = fd['P'];
        if (pageRef is PdfRef && !keptPages.contains(pageRef)) return false;
        if (fd['Subtype'] == const PdfName('Widget')) {
          return liveAnnots.contains(ref.num);
        }
        return liveAnnots.contains(ref.num) || pageRef == null;
      }
      final keptKids = <Object?>[];
      for (final k in kids) {
        if (k is PdfRef && keepField(k, depth + 1)) keptKids.add(k);
      }
      if (keptKids.length != kids.length) {
        if (keptKids.isEmpty) return false;
        w.replace(ref, {...fd, 'Kids': keptKids});
      }
      return keptKids.isNotEmpty;
    }

    final keptFields = <Object?>[
      for (final f in fields)
        if (f is PdfRef && keepField(f, 0)) f
    ];
    if (keptFields.length != fields.length) {
      if (keptFields.isEmpty) {
        catalog.remove('AcroForm');
        catChanged = true;
      } else {
        final newAcro = {...oldAcro, 'Fields': keptFields};
        if (acroRef is PdfRef) {
          w.replace(acroRef, newAcro);
        } else {
          catalog['AcroForm'] = newAcro;
          catChanged = true;
        }
      }
    }
  }

  if (catChanged) w.replace(rootRef, catalog);
}

bool _eqBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Canonical string form of a PDF dictionary/value for stream deduplication.
String _canonVal(Object? v) {
  if (v == null) return 'null';
  if (v is bool || v is int || v is double) return v.toString();
  if (v is PdfName) return '/${v.value}';
  if (v is PdfRef) return '${v.num} ${v.gen} R';
  if (v is PdfString) return '(${v.bytes.join(',')})';
  if (v is List) return '[${v.map(_canonVal).join(',')}]';
  if (v is Map<String, Object?>) {
    final keys = v.keys.toList()..sort();
    return '{${keys.map((k) => '$k:${_canonVal(v[k])}').join(',')}}';
  }
  return v.toString();
}

/// Replaces indirect references to byte-identical duplicate streams (>= 256 B)
/// with the first canonical ref, allowing PdfRewriter to drop duplicates.
void _deduplicateStreams(PdfRewriter w) {
  for (var pass = 0; pass < 2; pass++) {
    final visited = <int>{};
    final order = <int>[];
    void collect(Object? v) {
      if (v is PdfRef) {
        if (!visited.add(v.num)) return;
        collect(w.get(v.num));
        order.add(v.num);
      } else if (v is PdfStream) {
        collect(v.dict);
      } else if (v is List) {
        for (final x in v) {
          collect(x);
        }
      } else if (v is Map) {
        for (final x in v.values) {
          collect(x);
        }
      }
    }

    collect(w.trailer['Root']);
    collect(w.trailer['Info']);

    final byHash = <String, List<PdfRef>>{};
    final map = <int, PdfRef>{};
    for (final num in order) {
      final o = w.get(num);
      if (o is! PdfStream) continue;
      if (o.raw.length < 256) continue;
      final type = o.dict['Type'];
      if (type == const PdfName('XRef') || type == const PdfName('ObjStm')) {
        continue;
      }
      final sig = '${_canonVal(o.dict)}|${o.raw.length}|${md5.convert(o.raw)}';
      final group = byHash.putIfAbsent(sig, () => []);
      PdfRef? match;
      for (final canon in group) {
        final cs = w.get(canon.num) as PdfStream;
        if (_eqBytes(cs.raw, o.raw)) {
          match = canon;
          break;
        }
      }
      if (match != null) {
        map[num] = match;
      } else {
        group.add(PdfRef(num));
      }
    }
    if (map.isEmpty) return;

    Object? rewriteVal(Object? v, bool Function() markChanged) {
      if (v is PdfRef) {
        final repl = map[v.num];
        if (repl != null) {
          markChanged();
          return repl;
        }
        return v;
      }
      if (v is List<Object?>) {
        var changed = false;
        final out = [
          for (final x in v) rewriteVal(x, () => changed = true),
        ];
        if (changed) markChanged();
        return changed ? out : v;
      }
      if (v is Map<String, Object?>) {
        var changed = false;
        final out = <String, Object?>{
          for (final e in v.entries)
            e.key: rewriteVal(e.value, () => changed = true),
        };
        if (changed) markChanged();
        return changed ? out : v;
      }
      return v;
    }

    for (final num in order) {
      if (map.containsKey(num)) continue;
      final obj = w.get(num);
      var changed = false;
      if (obj is PdfStream) {
        final nd = rewriteVal(obj.dict, () => changed = true);
        if (changed && nd is Map<String, Object?>) {
          w.replace(PdfRef(num), PdfStream(nd, obj.raw));
        }
      } else {
        final nv = rewriteVal(obj, () => changed = true);
        if (changed) w.replace(PdfRef(num), nv);
      }
    }
    w.trailer = {
      for (final e in w.trailer.entries)
        e.key: rewriteVal(e.value, () => false),
    };
  }
}

/// Adds the bookmarks of the 2nd and later merged files (PDFium keeps only
/// the first file's), pointing at their pages in the merged file.
void _mergeOutlines(PdfRewriter w, List<PdfRef> outPages,
    List<PdfFile?> sources, List<int> pageCounts) {
  final rootRef = w.trailer['Root'];
  final catalog = w.dict(rootRef);
  if (catalog == null || rootRef is! PdfRef) return;

  // Page of source k, index i → page in the merged file.
  var offset = pageCounts.first;
  final newTop = <PdfRef>[];
  for (var k = 1; k < sources.length; k++) {
    final s = sources[k];
    final count = pageCounts[k];
    if (s == null) {
      offset += count;
      continue;
    }
    final srcPages = s.pageRefs();
    final pageMap = <int, PdfRef>{};
    for (var i = 0; i < srcPages.length && offset + i < outPages.length; i++) {
      pageMap[srcPages[i].num] = outPages[offset + i];
    }
    offset += count;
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
void _mergeForms(PdfRewriter w, List<PdfRef> pages, List<PdfFile?> sources) {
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
    if (s == null) continue;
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
void _dropBrokenPdfaClaim(PdfRewriter w, List<PdfFile?> sources) {
  final mine = _pdfaPart(w, w.trailer['Root']);
  if (mine == null) return;
  final parts = [
    for (final s in sources)
      () {
        if (s == null) return null;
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
    final movedByContentRef = <int, Map<String, Object?>>{};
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
      final existingXObjects =
          w.dict(w.dict(_pageResources(w, page))?['XObject']);
      final newXObjects = <String, Object?>{};
      Map<String, Object?>? colorSpaces;
      for (final ref in refs) {
        final already = movedByContentRef[ref.num];
        if (already != null) {
          newXObjects.addAll(already);
          continue;
        }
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
        final addedForRef = <String, Object?>{};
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
          while ((existingXObjects?.containsKey('SnapInl$moved') ?? false) ||
              newXObjects.containsKey('SnapInl$moved')) {
            moved++;
          }
          final name = 'SnapInl${moved++}';
          final refObj = w.add(PdfStream(d, im.data));
          newXObjects[name] = refObj;
          addedForRef[name] = refObj;
          out.add(content.sublist(at, im.start));
          out.add(latin1.encode('/$name Do'));
          at = im.end;
        }
        out.add(content.sublist(at));
        w.replace(
            ref,
            PdfStream({'Filter': const PdfName('FlateDecode')},
                deflate(out.takeBytes())));
        movedByContentRef[ref.num] = addedForRef;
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
