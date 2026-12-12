// A small reader and writer for PDF objects (the "COS" layer).
//
// PDFium draws and edits pages well but can't change document-level
// structures (the form field list, bookmarks, metadata) or replace a picture
// that is drawn inside a form object. This file reads a PDF into plain Dart
// values, lets callers change or add objects, and writes a compact new file:
// unreachable objects are dropped and small objects are packed into
// compressed object streams.
//
// Values: `null`, `bool`, `int`, `double`, [PdfName], [PdfString], [PdfRef],
// `List<Object?>` (array), `Map<String, Object?>` (dictionary, keys without
// the slash) and [PdfStream].

import 'dart:convert' show latin1, utf8;
import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;

class PdfObjectsException implements Exception {
  final String message;
  const PdfObjectsException(this.message);
  @override
  String toString() => 'PdfObjectsException: $message';
}

class PdfName {
  final String value;
  const PdfName(this.value);
  @override
  bool operator ==(Object other) => other is PdfName && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => '/$value';
}

class PdfRef {
  final int num;
  final int gen;
  const PdfRef(this.num, [this.gen = 0]);
  @override
  bool operator ==(Object other) =>
      other is PdfRef && other.num == num && other.gen == gen;
  @override
  int get hashCode => Object.hash(num, gen);
  @override
  String toString() => '$num $gen R';
}

class PdfString {
  final Uint8List bytes;
  final bool hex;
  const PdfString(this.bytes, {this.hex = false});

  /// Text of a string: UTF-16BE with BOM, UTF-8 with BOM, or PDFDocEncoding
  /// (treated as Latin-1, close enough for names and titles).
  String get text {
    final b = bytes;
    if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
      final codes = <int>[];
      for (var i = 2; i + 1 < b.length; i += 2) {
        codes.add((b[i] << 8) | b[i + 1]);
      }
      return String.fromCharCodes(codes);
    }
    if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
      return utf8.decode(b.sublist(3), allowMalformed: true);
    }
    return latin1.decode(b, allowInvalid: true);
  }

  /// A text string: Latin-1 when possible, otherwise UTF-16BE with BOM.
  static PdfString fromText(String s) {
    if (s.codeUnits.every((c) => c < 256)) {
      return PdfString(Uint8List.fromList(s.codeUnits));
    }
    final out = <int>[0xFE, 0xFF];
    for (final c in s.codeUnits) {
      out
        ..add(c >> 8)
        ..add(c & 0xFF);
    }
    return PdfString(Uint8List.fromList(out));
  }

  @override
  bool operator ==(Object other) =>
      other is PdfString && _bytesEqual(other.bytes, bytes);
  @override
  int get hashCode => Object.hashAll(bytes);
  @override
  String toString() => '($text)';
}

class PdfStream {
  final Map<String, Object?> dict;

  /// The stream's bytes exactly as stored (still encoded by its filters).
  Uint8List raw;
  PdfStream(this.dict, this.raw);
}

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ------------------------------------------------------------------ lexer

bool _isWhite(int c) =>
    c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0;

bool _isDelim(int c) =>
    c == 0x28 || // (
    c == 0x29 || // )
    c == 0x3C || // <
    c == 0x3E || // >
    c == 0x5B || // [
    c == 0x5D || // ]
    c == 0x7B || // {
    c == 0x7D || // }
    c == 0x2F || // /
    c == 0x25; // %

class _Keyword {
  final String word;
  const _Keyword(this.word);
}

/// Reads PDF tokens and objects from [b] starting at [pos].
class _Parser {
  final Uint8List b;
  int pos;

  /// Resolves an indirect /Length while reading a stream.
  final Object? Function(PdfRef ref)? resolve;

  _Parser(this.b, this.pos, {this.resolve});

  bool get atEnd => pos >= b.length;

  void skipWhite() {
    while (pos < b.length) {
      final c = b[pos];
      if (_isWhite(c)) {
        pos++;
      } else if (c == 0x25) {
        // Comment to end of line.
        while (pos < b.length && b[pos] != 0x0A && b[pos] != 0x0D) {
          pos++;
        }
      } else {
        break;
      }
    }
  }

  Object? next() {
    skipWhite();
    if (atEnd) throw const PdfObjectsException('unexpected end of file');
    final c = b[pos];
    if (c == 0x2F) return _name();
    if (c == 0x28) return _literal();
    if (c == 0x3C) {
      if (pos + 1 < b.length && b[pos + 1] == 0x3C) {
        pos += 2;
        return _dict();
      }
      return _hex();
    }
    if (c == 0x5B) {
      pos++;
      final arr = <Object?>[];
      while (true) {
        skipWhite();
        if (atEnd) throw const PdfObjectsException('unterminated array');
        if (b[pos] == 0x5D) {
          pos++;
          return arr;
        }
        arr.add(_value());
      }
    }
    if (c == 0x5D || c == 0x3E || c == 0x29 || c == 0x7D || c == 0x7B) {
      pos++;
      return _Keyword(String.fromCharCode(c));
    }
    if ((c >= 0x30 && c <= 0x39) || c == 0x2B || c == 0x2D || c == 0x2E) {
      return _number();
    }
    // Keyword.
    final start = pos;
    while (pos < b.length && !_isWhite(b[pos]) && !_isDelim(b[pos])) {
      pos++;
    }
    if (pos == start) {
      pos++;
      return _Keyword(String.fromCharCode(c));
    }
    final w = latin1.decode(b.sublist(start, pos));
    return switch (w) {
      'true' => true,
      'false' => false,
      'null' => null,
      _ => _Keyword(w),
    };
  }

  /// A value inside an array or dictionary: numbers may be refs "n g R".
  Object? _value() {
    final v = next();
    if (v is int && v >= 0) {
      final save = pos;
      skipWhite();
      if (!atEnd && b[pos] >= 0x30 && b[pos] <= 0x39) {
        final g = _number();
        if (g is int) {
          skipWhite();
          if (!atEnd &&
              b[pos] == 0x52 /* R */ &&
              (pos + 1 >= b.length ||
                  _isWhite(b[pos + 1]) ||
                  _isDelim(b[pos + 1]))) {
            pos++;
            return PdfRef(v, g);
          }
        }
      }
      pos = save;
    }
    if (v is _Keyword) {
      throw PdfObjectsException('unexpected "${v.word}"');
    }
    return v;
  }

  Object _number() {
    final start = pos;
    if (b[pos] == 0x2B || b[pos] == 0x2D) pos++;
    var dot = false;
    while (pos < b.length) {
      final c = b[pos];
      if (c >= 0x30 && c <= 0x39) {
        pos++;
      } else if (c == 0x2E && !dot) {
        dot = true;
        pos++;
      } else {
        break;
      }
    }
    var s = latin1.decode(b.sublist(start, pos));
    if (s == '-' || s == '+' || s == '.' || s == '-.' || s == '+.') return 0;
    // "--5" style garbage seen in broken files.
    s = s.replaceFirst(RegExp(r'^([+-])[+-]+'), r'$1');
    if (dot) return double.tryParse(s) ?? 0.0;
    return int.tryParse(s) ?? (double.tryParse(s)?.round() ?? 0);
  }

  PdfName _name() {
    pos++; // '/'
    final out = <int>[];
    while (pos < b.length && !_isWhite(b[pos]) && !_isDelim(b[pos])) {
      final c = b[pos];
      if (c == 0x23 && pos + 2 < b.length) {
        final h = int.tryParse(String.fromCharCodes([b[pos + 1], b[pos + 2]]),
            radix: 16);
        if (h != null) {
          out.add(h);
          pos += 3;
          continue;
        }
      }
      out.add(c);
      pos++;
    }
    return PdfName(latin1.decode(out));
  }

  PdfString _literal() {
    pos++; // '('
    final out = <int>[];
    var depth = 1;
    while (pos < b.length) {
      final c = b[pos++];
      if (c == 0x5C /* \ */) {
        if (pos >= b.length) break;
        final e = b[pos++];
        switch (e) {
          case 0x6E:
            out.add(0x0A);
          case 0x72:
            out.add(0x0D);
          case 0x74:
            out.add(0x09);
          case 0x62:
            out.add(0x08);
          case 0x66:
            out.add(0x0C);
          case 0x0D:
            if (pos < b.length && b[pos] == 0x0A) pos++;
          case 0x0A:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              var v = e - 0x30;
              for (var k = 0; k < 2 && pos < b.length; k++) {
                final d = b[pos];
                if (d < 0x30 || d > 0x37) break;
                v = v * 8 + (d - 0x30);
                pos++;
              }
              out.add(v & 0xFF);
            } else {
              out.add(e);
            }
        }
      } else if (c == 0x28) {
        depth++;
        out.add(c);
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) break;
        out.add(c);
      } else {
        out.add(c);
      }
    }
    return PdfString(Uint8List.fromList(out));
  }

  PdfString _hex() {
    pos++; // '<'
    final digits = <int>[];
    while (pos < b.length && b[pos] != 0x3E) {
      final c = b[pos++];
      final v = c >= 0x30 && c <= 0x39
          ? c - 0x30
          : c >= 0x41 && c <= 0x46
              ? c - 0x37
              : c >= 0x61 && c <= 0x66
                  ? c - 0x57
                  : -1;
      if (v >= 0) digits.add(v);
    }
    pos++; // '>'
    if (digits.length.isOdd) digits.add(0);
    final out = Uint8List(digits.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = (digits[2 * i] << 4) | digits[2 * i + 1];
    }
    return PdfString(out, hex: true);
  }

  Map<String, Object?> _dict() {
    final d = <String, Object?>{};
    while (true) {
      skipWhite();
      if (atEnd) throw const PdfObjectsException('unterminated dictionary');
      if (b[pos] == 0x3E && pos + 1 < b.length && b[pos + 1] == 0x3E) {
        pos += 2;
        return d;
      }
      final k = next();
      if (k is! PdfName) {
        // Skip junk keys rather than fail.
        if (k is _Keyword && k.word == '>') continue;
        continue;
      }
      skipWhite();
      if (!atEnd &&
          b[pos] == 0x3E &&
          pos + 1 < b.length &&
          b[pos + 1] == 0x3E) {
        d[k.value] = null;
        continue;
      }
      d[k.value] = _value();
    }
  }

  /// Reads "n g obj <object> [stream…] endobj" at [pos].
  (int, int, Object?) indirect() {
    final n = next();
    final g = next();
    final kw = next();
    if (n is! int || g is! int || kw is! _Keyword || kw.word != 'obj') {
      throw const PdfObjectsException('not an object header');
    }
    final v = _value();
    if (v is Map<String, Object?>) {
      final save = pos;
      skipWhite();
      if (_startsWith('stream')) {
        pos += 6;
        if (pos < b.length && b[pos] == 0x0D) pos++;
        if (pos < b.length && b[pos] == 0x0A) pos++;
        final start = pos;
        var len = v['Length'];
        if (len is PdfRef) len = resolve?.call(len);
        int end;
        if (len is int &&
            len >= 0 &&
            start + len <= b.length &&
            _endstreamNear(start + len)) {
          end = start + len;
        } else {
          end = _findEndstream(start);
        }
        pos = end;
        skipWhite();
        if (_startsWith('endstream')) pos += 9;
        return (n, g, PdfStream(v, Uint8List.sublistView(b, start, end)));
      }
      pos = save;
    }
    return (n, g, v);
  }

  bool _startsWith(String s) {
    if (pos + s.length > b.length) return false;
    for (var i = 0; i < s.length; i++) {
      if (b[pos + i] != s.codeUnitAt(i)) return false;
    }
    return true;
  }

  bool _endstreamNear(int at) {
    var p = at;
    while (p < b.length && p < at + 4 && _isWhite(b[p])) {
      p++;
    }
    const w = 'endstream';
    if (p + w.length > b.length) return false;
    for (var i = 0; i < w.length; i++) {
      if (b[p + i] != w.codeUnitAt(i)) return false;
    }
    return true;
  }

  int _findEndstream(int start) {
    const w = 'endstream';
    for (var p = start; p + w.length <= b.length; p++) {
      if (b[p] == 0x65) {
        var ok = true;
        for (var i = 1; i < w.length; i++) {
          if (b[p + i] != w.codeUnitAt(i)) {
            ok = false;
            break;
          }
        }
        if (ok) {
          var e = p;
          if (e > start && b[e - 1] == 0x0A) e--;
          if (e > start && b[e - 1] == 0x0D) e--;
          return e;
        }
      }
    }
    throw const PdfObjectsException('stream without endstream');
  }
}

// ---------------------------------------------------------------- filters

Uint8List _inflate(Uint8List data) {
  try {
    return Uint8List.fromList(ZLibDecoder().convert(data));
  } catch (_) {
    // Some writers omit the zlib header or checksum.
    if (data.length > 2) {
      try {
        return Uint8List.fromList(
            ZLibDecoder(raw: true).convert(Uint8List.sublistView(data, 2)));
      } catch (_) {}
    }
    return Uint8List.fromList(ZLibDecoder(raw: true).convert(data));
  }
}

/// ASCII85 (base-85) decoding, up to the "~>" end marker.
Uint8List ascii85Decode(Uint8List data) {
  final out = BytesBuilder(copy: false);
  final group = <int>[];
  var i = 0;
  if (data.length >= 2 && data[0] == 0x3C && data[1] == 0x7E) i = 2; // <~
  for (; i < data.length; i++) {
    final c = data[i];
    if (c == 0x7E) break; // ~>
    if (_isWhite(c)) continue;
    if (c == 0x7A && group.isEmpty) {
      out.add(const [0, 0, 0, 0]); // z
      continue;
    }
    if (c < 0x21 || c > 0x75) continue;
    group.add(c - 33);
    if (group.length == 5) {
      var v = 0;
      for (final d in group) {
        v = v * 85 + d;
      }
      out.add([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);
      group.clear();
    }
  }
  if (group.isNotEmpty) {
    final n = group.length;
    while (group.length < 5) {
      group.add(84);
    }
    var v = 0;
    for (final d in group) {
      v = v * 85 + d;
    }
    final bytes = [
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF
    ];
    out.add(bytes.sublist(0, n - 1));
  }
  return out.takeBytes();
}

Uint8List _asciiHexDecode(Uint8List data) {
  final digits = <int>[];
  for (final c in data) {
    if (c == 0x3E) break;
    final v = c >= 0x30 && c <= 0x39
        ? c - 0x30
        : c >= 0x41 && c <= 0x46
            ? c - 0x37
            : c >= 0x61 && c <= 0x66
                ? c - 0x57
                : -1;
    if (v >= 0) digits.add(v);
  }
  if (digits.length.isOdd) digits.add(0);
  return Uint8List.fromList([
    for (var i = 0; i < digits.length; i += 2) (digits[i] << 4) | digits[i + 1]
  ]);
}

Uint8List deflate(Uint8List data, {int level = 9}) =>
    Uint8List.fromList(ZLibEncoder(level: level).convert(data));

Uint8List _lzwDecode(Uint8List data, Map<String, Object?>? parms) {
  final early = (parms?['EarlyChange'] as int?) == 0 ? 0 : 1;
  final out = BytesBuilder(copy: false);
  final table = <Uint8List>[
    for (var i = 0; i < 256; i++) Uint8List.fromList([i]),
    Uint8List(0), // 256: Clear
    Uint8List(0), // 257: EOD
  ];
  var codeBits = 9;
  Uint8List? prev;
  var pos = 0, bitBuf = 0, bitCount = 0;

  int? nextCode() {
    while (bitCount < codeBits) {
      if (pos >= data.length) return null;
      bitBuf = (bitBuf << 8) | data[pos++];
      bitCount += 8;
    }
    bitCount -= codeBits;
    final code = (bitBuf >> bitCount) & ((1 << codeBits) - 1);
    bitBuf &= (1 << bitCount) - 1;
    return code;
  }

  while (true) {
    final code = nextCode();
    if (code == null || code == 257) break;
    if (code == 256) {
      table.length = 258;
      codeBits = 9;
      prev = null;
      continue;
    }
    final Uint8List entry;
    if (code < table.length) {
      entry = table[code];
    } else if (code == table.length && prev != null) {
      entry = Uint8List.fromList([...prev, prev[0]]);
    } else {
      break;
    }
    out.add(entry);
    if (prev != null && table.length < 4096) {
      table.add(Uint8List.fromList([...prev, entry[0]]));
      if (table.length + early >= (1 << codeBits) && codeBits < 12) {
        codeBits++;
      }
    }
    prev = entry;
  }
  return out.takeBytes();
}

Uint8List _runLengthDecode(Uint8List data) {
  final out = BytesBuilder(copy: false);
  var i = 0;
  while (i < data.length) {
    final len = data[i++];
    if (len == 128) break;
    if (len < 128) {
      final count = math.min(len + 1, data.length - i);
      out.add(Uint8List.sublistView(data, i, i + count));
      i += count;
    } else {
      if (i >= data.length) break;
      final b = data[i++];
      final count = 257 - len;
      out.add(Uint8List(count)..fillRange(0, count, b));
    }
  }
  return out.takeBytes();
}

Uint8List _unpredict(Uint8List data, Map<String, Object?>? parms) {
  final predictor = parms?['Predictor'];
  if (predictor is! int) return data;
  final colors = (parms?['Colors'] as int?) ?? 1;
  final bpc = (parms?['BitsPerComponent'] as int?) ?? 8;
  final columns = (parms?['Columns'] as int?) ?? 1;
  if (predictor == 2) {
    if (bpc != 8) return data;
    final rowLen = colors * columns;
    if (rowLen <= 0) return data;
    final out = Uint8List.fromList(data);
    for (var rowStart = 0;
        rowStart + rowLen <= out.length;
        rowStart += rowLen) {
      for (var i = colors; i < rowLen; i++) {
        out[rowStart + i] =
            (out[rowStart + i] + out[rowStart + i - colors]) & 0xFF;
      }
    }
    return out;
  }
  if (predictor < 10) return data;
  final bpp = math.max(1, (colors * bpc + 7) ~/ 8);
  final rowLen = (colors * bpc * columns + 7) ~/ 8;
  final out = BytesBuilder(copy: false);
  var prev = Uint8List(rowLen);
  var p = 0;
  while (p + 1 + rowLen <= data.length) {
    final type = data[p];
    final row = Uint8List.fromList(data.sublist(p + 1, p + 1 + rowLen));
    for (var i = 0; i < rowLen; i++) {
      final a = i >= bpp ? row[i - bpp] : 0;
      final up = prev[i];
      final c = i >= bpp ? prev[i - bpp] : 0;
      switch (type) {
        case 1:
          row[i] = (row[i] + a) & 0xFF;
        case 2:
          row[i] = (row[i] + up) & 0xFF;
        case 3:
          row[i] = (row[i] + ((a + up) >> 1)) & 0xFF;
        case 4:
          final pa = (up - c).abs(), pb = (a - c).abs();
          final pc = (a + up - 2 * c).abs();
          final pr = pa <= pb && pa <= pc ? a : (pb <= pc ? up : c);
          row[i] = (row[i] + pr) & 0xFF;
      }
    }
    out.add(row);
    prev = row;
    p += 1 + rowLen;
  }
  return out.takeBytes();
}

// ---------------------------------------------------------------- document

class _XrefEntry {
  final int type; // 1 = offset, 2 = in object stream
  final int a; // offset, or object stream number
  final int b; // generation, or index in the object stream
  const _XrefEntry(this.type, this.a, this.b);
}

/// A parsed PDF file. Objects are read lazily.
class PdfFile {
  final Uint8List bytes;
  final Map<int, _XrefEntry> _xref = {};
  final Map<int, Object?> _cache = {};
  final Map<int, (List<int>, int, Uint8List)> _objStreams = {};
  late final Map<String, Object?> trailer;

  PdfFile._(this.bytes);

  /// Parses [bytes]. Throws [PdfObjectsException] for encrypted or
  /// unreadable files.
  factory PdfFile.parse(Uint8List bytes) {
    final f = PdfFile._(bytes);
    Map<String, Object?>? trailer;
    try {
      trailer = f._readAllXref();
    } catch (_) {
      trailer = null;
    }
    if (trailer == null || trailer['Root'] is! PdfRef || f._xref.isEmpty) {
      trailer = f._reconstruct();
    }
    if (trailer['Encrypt'] != null) {
      throw const PdfObjectsException('encrypted');
    }
    f.trailer = trailer;
    if (f.catalog == null) {
      // The xref pointed at junk: try rebuilding from the objects.
      f._xref.clear();
      f._cache.clear();
      f.trailer = f._reconstruct();
      if (f.catalog == null) throw const PdfObjectsException('no catalog');
    }
    return f;
  }

  int get maxObjectNumber =>
      _xref.keys.isEmpty ? 0 : _xref.keys.reduce(math.max);

  Iterable<int> get objectNumbers => _xref.keys;

  Map<String, Object?>? get catalog => dict(trailer['Root']);

  int _findStartxref() {
    const w = 'startxref';
    final from = math.max(0, bytes.length - 4096);
    for (var p = bytes.length - w.length; p >= from; p--) {
      var ok = true;
      for (var i = 0; i < w.length; i++) {
        if (bytes[p + i] != w.codeUnitAt(i)) {
          ok = false;
          break;
        }
      }
      if (ok) {
        final ps = _Parser(bytes, p + w.length);
        final v = ps.next();
        if (v is int) return v;
      }
    }
    throw const PdfObjectsException('no startxref');
  }

  Map<String, Object?> _readAllXref() {
    var offset = _findStartxref();
    Map<String, Object?>? first;
    final seen = <int>{};
    while (offset >= 0 && offset < bytes.length && seen.add(offset)) {
      final t = _readXrefAt(offset);
      first ??= t;
      final stm = t['XRefStm'];
      if (stm is int) _readXrefAt(stm);
      final prev = t['Prev'];
      if (prev is! int) break;
      offset = prev;
    }
    return first!;
  }

  Map<String, Object?> _readXrefAt(int offset) {
    final ps = _Parser(bytes, offset);
    ps.skipWhite();
    if (ps._startsWith('xref')) {
      ps.pos += 4;
      while (true) {
        ps.skipWhite();
        if (ps._startsWith('trailer')) {
          ps.pos += 7;
          final t = ps.next();
          if (t is! Map<String, Object?>) {
            throw const PdfObjectsException('bad trailer');
          }
          return t;
        }
        final start = ps.next();
        final count = ps.next();
        if (start is! int || count is! int) {
          throw const PdfObjectsException('bad xref section');
        }
        for (var i = 0; i < count; i++) {
          final off = ps.next();
          final gen = ps.next();
          final kind = ps.next();
          if (off is! int || gen is! int || kind is! _Keyword) {
            throw const PdfObjectsException('bad xref entry');
          }
          final n = start + i;
          if (kind.word == 'n' && off > 0 && !_xref.containsKey(n)) {
            _xref[n] = _XrefEntry(1, off, gen);
          } else if (!_xref.containsKey(n) && kind.word == 'f') {
            _xref[n] = const _XrefEntry(0, 0, 0);
          }
        }
      }
    }
    // Cross-reference stream.
    final (_, _, obj) = ps.indirect();
    if (obj is! PdfStream) throw const PdfObjectsException('bad xref stream');
    final d = obj.dict;
    final data = decodeStream(obj);
    final w = (d['W'] as List).cast<int>();
    final size = d['Size'] as int;
    final index = (d['Index'] as List?)?.cast<int>() ?? [0, size];
    final rowLen = w.fold<int>(0, (a, x) => a + x);
    var p = 0;
    int field(int width, int def) {
      if (width == 0) return def;
      var v = 0;
      for (var i = 0; i < width; i++) {
        v = (v << 8) | data[p++];
      }
      return v;
    }

    for (var s = 0; s + 1 < index.length; s += 2) {
      for (var i = 0; i < index[s + 1]; i++) {
        if (p + rowLen > data.length) break;
        final type = field(w[0], 1);
        final a = field(w[1], 0);
        final b = field(w[2], 0);
        final n = index[s] + i;
        if (_xref.containsKey(n)) continue;
        if (type == 1 || type == 2) {
          _xref[n] = _XrefEntry(type, a, b);
        } else {
          _xref[n] = const _XrefEntry(0, 0, 0);
        }
      }
    }
    return d;
  }

  /// Rebuilds the object table by scanning for "n g obj".
  Map<String, Object?> _reconstruct() {
    _xref.clear();
    final re = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    final text = latin1.decode(bytes, allowInvalid: true);
    Map<String, Object?>? trailer;
    for (final m in re.allMatches(text)) {
      final n = int.parse(m.group(1)!);
      final g = int.parse(m.group(2)!);
      if (m.start > 0 &&
          !_isWhite(bytes[m.start - 1]) &&
          !_isDelim(bytes[m.start - 1])) {
        continue;
      }
      _xref[n] = _XrefEntry(1, m.start, g);
    }
    // Objects inside object streams.
    for (final n in _xref.keys.toList()) {
      final o = _rawGet(n);
      if (o is PdfStream && (o.dict['Type'] == const PdfName('ObjStm'))) {
        try {
          final (nums, _, _) = _loadObjStm(n);
          for (var i = 0; i < nums.length; i++) {
            _xref.putIfAbsent(nums[i], () => _XrefEntry(2, n, i));
          }
        } catch (_) {}
      }
      if (o is PdfStream && o.dict['Type'] == const PdfName('XRef')) {
        trailer ??= o.dict;
      }
    }
    final tPos = text.lastIndexOf('trailer');
    if (tPos >= 0) {
      try {
        final t = _Parser(bytes, tPos + 7).next();
        if (t is Map<String, Object?> && t['Root'] is PdfRef) trailer = t;
      } catch (_) {}
    }
    if (trailer == null || trailer['Root'] is! PdfRef) {
      for (final n in _xref.keys) {
        final o = get(n);
        if (o is Map && o['Type'] == const PdfName('Catalog')) {
          trailer = {...?trailer, 'Root': PdfRef(n)};
          break;
        }
      }
    }
    if (trailer == null) throw const PdfObjectsException('no trailer');
    return trailer;
  }

  (List<int>, int, Uint8List) _loadObjStm(int n) {
    final cached = _objStreams[n];
    if (cached != null) return cached;
    final s = _rawGet(n);
    if (s is! PdfStream) throw const PdfObjectsException('bad object stream');
    final data = decodeStream(s);
    final count = s.dict['N'] as int;
    final first = s.dict['First'] as int;
    final ps = _Parser(data, 0);
    final nums = <int>[];
    final offs = <int>[];
    for (var i = 0; i < count; i++) {
      nums.add(ps.next() as int);
      offs.add(ps.next() as int);
    }
    // Store offsets after the numbers (index → offset).
    final r = (nums, first, data);
    _objStreams[n] = r;
    _objStmOffsets[n] = offs;
    return r;
  }

  final Map<int, List<int>> _objStmOffsets = {};

  Object? _rawGet(int n) {
    final e = _xref[n];
    if (e == null || e.type != 1) return null;
    try {
      final ps = _Parser(bytes, e.a, resolve: (r) => get(r.num));
      final (num, _, v) = ps.indirect();
      if (num != n) return null;
      return v;
    } catch (_) {
      return null;
    }
  }

  /// The object with number [n], or null.
  Object? get(int n) {
    if (_cache.containsKey(n)) return _cache[n];
    _cache[n] = null; // guards against cycles while reading /Length
    final e = _xref[n];
    Object? v;
    if (e != null && e.type == 1) {
      v = _rawGet(n);
    } else if (e != null && e.type == 2) {
      try {
        final (_, first, data) = _loadObjStm(e.a);
        final offs = _objStmOffsets[e.a]!;
        if (e.b < offs.length) {
          v = _Parser(data, first + offs[e.b])._value();
        }
      } catch (_) {
        v = null;
      }
    }
    _cache[n] = v;
    return v;
  }

  /// Follows a reference.
  Object? resolve(Object? v) => v is PdfRef ? get(v.num) : v;

  Map<String, Object?>? dict(Object? v) {
    final r = resolve(v);
    if (r is Map<String, Object?>) return r;
    if (r is PdfStream) return r.dict;
    return null;
  }

  List<Object?>? array(Object? v) {
    final r = resolve(v);
    return r is List<Object?> ? r : null;
  }

  /// Decoded bytes of [s] (Flate/LZW with predictors, ASCII85, ASCIIHex,
  /// RunLength). Throws [PdfObjectsException] for unsupported filters.
  Uint8List decodeStream(PdfStream s) => decodePdfStream(s, resolve);

  /// Page objects in order, as references.
  List<PdfRef> pageRefs() {
    final out = <PdfRef>[];
    final seen = <int>{};
    void walk(Object? node) {
      if (node is! PdfRef || !seen.add(node.num)) return;
      final d = dict(node);
      if (d == null) return;
      final type = d['Type'];
      final kids = array(d['Kids']);
      if (type == const PdfName('Pages') || (type == null && kids != null)) {
        for (final k in kids ?? const []) {
          walk(k);
        }
      } else {
        out.add(node);
      }
    }

    walk(catalog?['Pages']);
    return out;
  }
}

/// Decodes a stream's Flate data (with PNG predictors).
Uint8List decodePdfStream(PdfStream s, [Object? Function(Object?)? resolve]) {
  Object? r(Object? v) => resolve == null ? v : resolve(v);
  final f = r(s.dict['Filter']);
  final filters = f == null
      ? const <Object?>[]
      : f is List
          ? f.map(r).toList()
          : [f];
  final p = r(s.dict['DecodeParms']);
  final parms = p is List ? p.map(r).toList() : [p];
  var data = s.raw;
  for (var i = 0; i < filters.length; i++) {
    final name = filters[i];
    if (name is! PdfName) throw const PdfObjectsException('bad filter');
    final parm = i < parms.length ? parms[i] : null;
    if (name.value == 'FlateDecode' || name.value == 'Fl') {
      data = _unpredict(
          _inflate(data), parm is Map<String, Object?> ? parm : null);
    } else if (name.value == 'LZWDecode' || name.value == 'LZW') {
      final pMap = parm is Map<String, Object?> ? parm : null;
      data = _unpredict(_lzwDecode(data, pMap), pMap);
    } else if (name.value == 'RunLengthDecode' || name.value == 'RL') {
      data = _runLengthDecode(data);
    } else if (name.value == 'ASCII85Decode' || name.value == 'A85') {
      data = ascii85Decode(data);
    } else if (name.value == 'ASCIIHexDecode' || name.value == 'AHx') {
      data = _asciiHexDecode(data);
    } else {
      throw PdfObjectsException('filter ${name.value} not supported');
    }
  }
  return data;
}

// ------------------------------------------------------------------ writer

/// Builds a new PDF from a [PdfFile], with replaced and added objects.
class PdfRewriter {
  final PdfFile src;
  final Map<int, Object?> _replaced = {};
  final List<Object?> _added = [];
  late Map<String, Object?> trailer = {
    for (final e in src.trailer.entries)
      if (const {'Root', 'Info', 'ID'}.contains(e.key)) e.key: e.value,
  };

  PdfRewriter(this.src);

  int get _firstNew => src.maxObjectNumber + 1;

  /// The current value of object [n] (replaced, added or original).
  Object? get(int n) {
    if (_replaced.containsKey(n)) return _replaced[n];
    final i = n - _firstNew;
    if (i >= 0 && i < _added.length) return _added[i];
    return src.get(n);
  }

  Object? resolve(Object? v) => v is PdfRef ? get(v.num) : v;

  Map<String, Object?>? dict(Object? v) {
    final r = resolve(v);
    if (r is Map<String, Object?>) return r;
    if (r is PdfStream) return r.dict;
    return null;
  }

  List<Object?>? array(Object? v) {
    final r = resolve(v);
    return r is List<Object?> ? r : null;
  }

  void replace(PdfRef ref, Object? value) => _replaced[ref.num] = value;

  PdfRef add(Object? value) {
    _added.add(value);
    return PdfRef(_firstNew + _added.length - 1);
  }

  /// A copy of [value] from another file, with all objects it refers to
  /// added here (each copied once per [map]).
  Object? importValue(PdfFile from, Object? value, Map<int, PdfRef> map) {
    if (value is PdfRef) {
      final existing = map[value.num];
      if (existing != null) return existing;
      final placeholder = add(null);
      map[value.num] = placeholder;
      final copied = importValue(from, from.get(value.num), map);
      _added[placeholder.num - _firstNew] = copied;
      return placeholder;
    }
    if (value is Map<String, Object?>) {
      return {
        for (final e in value.entries) e.key: importValue(from, e.value, map)
      };
    }
    if (value is List<Object?>) {
      return [for (final v in value) importValue(from, v, map)];
    }
    if (value is PdfStream) {
      return PdfStream(
          importValue(from, value.dict, map) as Map<String, Object?>,
          value.raw);
    }
    return value;
  }

  /// Writes the new file. Only objects reachable from the trailer are kept.
  /// [objectStreams] packs small objects into compressed object streams
  /// (not allowed in PDF/A-1). [compressStreams] Flate-compresses streams
  /// that have no filter.
  Uint8List save({bool objectStreams = true, bool compressStreams = true}) {
    // 1. Reachable objects, numbered in visiting order.
    final order = <int>[];
    final newNum = <int, int>{};
    final queue = <int>[];
    void visit(Object? v) {
      if (v is PdfRef) {
        if (!newNum.containsKey(v.num) && get(v.num) != null) {
          newNum[v.num] = order.length + 1;
          order.add(v.num);
          queue.add(v.num);
        }
      } else if (v is Map<String, Object?>) {
        for (final x in v.values) {
          visit(x);
        }
      } else if (v is List<Object?>) {
        for (final x in v) {
          visit(x);
        }
      } else if (v is PdfStream) {
        visit(v.dict);
      }
    }

    visit(trailer['Root']);
    visit(trailer['Info']);
    for (var i = 0; i < queue.length; i++) {
      visit(get(queue[i]));
    }

    final out = BytesBuilder(copy: false);
    final header = objectStreams ? '%PDF-1.7\n' : '%PDF-1.4\n';
    out.add(latin1.encode(header));
    out.add(const [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    final offsets = <int, int>{}; // new number → byte offset
    final inStream = <int, (int, int)>{}; // new number → (objstm, index)
    final ser = _Serializer(newNum);

    final small = <int>[]; // new numbers of non-stream objects
    for (var i = 0; i < order.length; i++) {
      final n = newNum[order[i]]!;
      var v = get(order[i]);
      if (v is PdfStream) {
        if (compressStreams) v = _compressed(v);
        offsets[n] = out.length;
        out.add(latin1.encode('$n 0 obj\n'));
        ser.stream(out, v);
        out.add(latin1.encode('\nendobj\n'));
      } else if (objectStreams) {
        small.add(order[i]);
      } else {
        offsets[n] = out.length;
        out.add(latin1.encode('$n 0 obj\n'));
        out.add(ser.bytes(v));
        out.add(latin1.encode('\nendobj\n'));
      }
    }

    var next = order.length + 1;
    if (objectStreams && small.isNotEmpty) {
      for (var s = 0; s < small.length; s += 200) {
        final chunk = small.sublist(s, math.min(small.length, s + 200));
        final stmNum = next++;
        final body = BytesBuilder(copy: false);
        final head = StringBuffer();
        for (var k = 0; k < chunk.length; k++) {
          final n = newNum[chunk[k]]!;
          head.write('$n ${body.length} ');
          body.add(ser.bytes(get(chunk[k])));
          body.addByte(0x0A);
          inStream[n] = (stmNum, k);
        }
        final headBytes = latin1.encode('${head.toString().trim()}\n');
        final data = Uint8List.fromList([...headBytes, ...body.takeBytes()]);
        final packed = deflate(data);
        offsets[stmNum] = out.length;
        out.add(latin1.encode('$stmNum 0 obj\n'));
        out.add(latin1
            .encode('<</Type/ObjStm/N ${chunk.length}/First ${headBytes.length}'
                '/Filter/FlateDecode/Length ${packed.length}>>\nstream\n'));
        out.add(packed);
        out.add(latin1.encode('\nendstream\nendobj\n'));
      }
    }

    final id = _id();
    final root = ser.text(trailer['Root']);
    final infoRef = trailer['Info'];
    final info = infoRef is PdfRef && newNum.containsKey(infoRef.num)
        ? '/Info ${ser.text(infoRef)}'
        : '';

    if (objectStreams) {
      final xrefNum = next++;
      final size = next;
      final xrefOffset = out.length;
      offsets[xrefNum] = xrefOffset;
      final rows = BytesBuilder(copy: false);
      for (var n = 0; n < size; n++) {
        final o = offsets[n];
        final s = inStream[n];
        if (n == 0) {
          rows.add(const [0, 0, 0, 0, 0, 0xFF, 0xFF]);
        } else if (s != null) {
          rows.add([
            2,
            (s.$1 >> 24) & 0xFF,
            (s.$1 >> 16) & 0xFF,
            (s.$1 >> 8) & 0xFF,
            s.$1 & 0xFF,
            (s.$2 >> 8) & 0xFF,
            s.$2 & 0xFF,
          ]);
        } else if (o != null) {
          rows.add([
            1,
            (o >> 24) & 0xFF,
            (o >> 16) & 0xFF,
            (o >> 8) & 0xFF,
            o & 0xFF,
            0,
            0,
          ]);
        } else {
          rows.add(const [0, 0, 0, 0, 0, 0, 0]);
        }
      }
      final packed = deflate(rows.takeBytes());
      out.add(latin1.encode('$xrefNum 0 obj\n'));
      out.add(
          latin1.encode('<</Type/XRef/Size $size/W[1 4 2]/Root $root$info$id'
              '/Filter/FlateDecode/Length ${packed.length}>>\nstream\n'));
      out.add(packed);
      out.add(latin1.encode('\nendstream\nendobj\n'));
      out.add(latin1.encode('startxref\n$xrefOffset\n%%EOF\n'));
    } else {
      final size = next;
      final xrefOffset = out.length;
      final x = StringBuffer('xref\n0 $size\n0000000000 65535 f\r\n');
      for (var n = 1; n < size; n++) {
        final o = offsets[n];
        x.write(o == null
            ? '0000000000 00000 f\r\n'
            : '${o.toString().padLeft(10, '0')} 00000 n\r\n');
      }
      x.write('trailer\n<</Size $size/Root $root$info$id>>\n');
      x.write('startxref\n$xrefOffset\n%%EOF\n');
      out.add(latin1.encode(x.toString()));
    }
    return out.takeBytes();
  }

  String _id() {
    final old = src.resolve(trailer['ID']);
    if (old is List && old.length == 2 && old[0] is PdfString) {
      final a = old[0] as PdfString;
      final b = md5
          .convert([...a.bytes, ...DateTime.now().toIso8601String().codeUnits]);
      return '/ID[<${_hexOf(a.bytes)}><${b.toString()}>]';
    }
    final h =
        md5.convert(DateTime.now().toIso8601String().codeUnits).toString();
    return '/ID[<$h><$h>]';
  }

  static PdfStream _compressed(PdfStream s) {
    if (s.dict.containsKey('Filter') || s.raw.length < 64) return s;
    final type = s.dict['Type'];
    if (type == const PdfName('Metadata')) return s;
    final packed = deflate(s.raw);
    if (packed.length >= s.raw.length) return s;
    return PdfStream(
        {...s.dict, 'Filter': const PdfName('FlateDecode')}
          ..remove('DecodeParms'),
        packed);
  }
}

String _hexOf(Uint8List b) {
  final sb = StringBuffer();
  for (final x in b) {
    sb.write(x.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

class _Serializer {
  final Map<int, int> newNum;
  _Serializer(this.newNum);

  String text(Object? v) => latin1.decode(bytes(v));

  Uint8List bytes(Object? v) {
    final out = BytesBuilder(copy: false);
    _write(out, v);
    return out.takeBytes();
  }

  void stream(BytesBuilder out, PdfStream s) {
    final d = {...s.dict, 'Length': s.raw.length};
    _write(out, d);
    out.add(latin1.encode('\nstream\n'));
    out.add(s.raw);
    out.add(latin1.encode('\nendstream'));
  }

  static final _nameSafe = List<bool>.generate(256, (c) {
    if (c < 0x21 || c > 0x7E || c == 0x23) return false;
    return !_isDelim(c);
  });

  void _write(BytesBuilder out, Object? v) {
    if (v == null) {
      out.add(const [0x6E, 0x75, 0x6C, 0x6C]); // null
    } else if (v is bool) {
      out.add(latin1.encode(v ? 'true' : 'false'));
    } else if (v is int) {
      out.add(latin1.encode('$v'));
    } else if (v is double) {
      out.add(latin1.encode(_num(v)));
    } else if (v is PdfName) {
      out.addByte(0x2F);
      for (final c in latin1.encode(v.value)) {
        if (_nameSafe[c]) {
          out.addByte(c);
        } else {
          out.add(latin1.encode('#${c.toRadixString(16).padLeft(2, '0')}'));
        }
      }
    } else if (v is PdfString) {
      if (v.hex) {
        out.add(latin1.encode('<${_hexOf(v.bytes)}>'));
      } else {
        out.addByte(0x28);
        for (final c in v.bytes) {
          if (c == 0x28 || c == 0x29 || c == 0x5C) {
            out
              ..addByte(0x5C)
              ..addByte(c);
          } else if (c == 0x0D) {
            out.add(const [0x5C, 0x72]);
          } else {
            out.addByte(c);
          }
        }
        out.addByte(0x29);
      }
    } else if (v is PdfRef) {
      final n = newNum[v.num];
      out.add(latin1.encode(n == null ? 'null' : '$n 0 R'));
    } else if (v is List<Object?>) {
      out.addByte(0x5B);
      for (var i = 0; i < v.length; i++) {
        if (i > 0) out.addByte(0x20);
        _write(out, v[i]);
      }
      out.addByte(0x5D);
    } else if (v is Map<String, Object?>) {
      out.add(const [0x3C, 0x3C]);
      for (final e in v.entries) {
        _write(out, PdfName(e.key));
        final x = e.value;
        if (x is! PdfName && x is! List && x is! Map && x is! PdfString) {
          out.addByte(0x20);
        }
        _write(out, x);
      }
      out.add(const [0x3E, 0x3E]);
    } else if (v is PdfStream) {
      // A stream can't be a direct value; write its dictionary.
      _write(out, v.dict);
    } else {
      out.add(latin1.encode('null'));
    }
  }

  static String _num(double d) {
    if (d.isNaN || d.isInfinite) return '0';
    if (d == d.roundToDouble() && d.abs() < 1e15) return d.round().toString();
    var s = d.toStringAsFixed(6);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    if (s == '-0') s = '0';
    return s;
  }
}

// ----------------------------------------------------------- inline images

/// An inline image (BI … ID … EI) found in a content stream.
class InlineImage {
  /// Byte range of the whole BI … EI sequence in the content.
  final int start, end;

  /// Its dictionary, keys and values as written (abbreviations allowed).
  final Map<String, Object?> dict;

  /// The image data as stored (still encoded by its filters).
  final Uint8List data;
  const InlineImage(this.start, this.end, this.dict, this.data);
}

/// Inline images in decoded [content], in order. Unreadable content gives
/// whatever was found before the problem.
List<InlineImage> findInlineImages(Uint8List content) {
  final out = <InlineImage>[];
  final p = _Parser(content, 0);
  while (true) {
    p.skipWhite();
    if (p.atEnd) break;
    final tokStart = p.pos;
    Object? t;
    try {
      t = p.next();
    } catch (_) {
      p.pos = tokStart + 1;
      continue;
    }
    if (t is! _Keyword || t.word != 'BI') continue;
    try {
      final dict = <String, Object?>{};
      while (true) {
        p.skipWhite();
        if (p._startsWith('ID') &&
            (p.pos + 2 >= content.length || _isWhite(content[p.pos + 2]))) {
          p.pos += 2;
          break;
        }
        final k = p.next();
        if (k is! PdfName) throw const PdfObjectsException('bad inline image');
        dict[k.value] = p._value();
      }
      if (p.pos < content.length && _isWhite(content[p.pos])) p.pos++;
      final dataStart = p.pos;
      int dataEnd;
      final len = dict['L'] ?? dict['Length'];
      if (len is int && dataStart + len <= content.length) {
        dataEnd = dataStart + len;
        p.pos = dataEnd;
        p.skipWhite();
        if (!p._startsWith('EI')) throw const PdfObjectsException('no EI');
        p.pos += 2;
      } else {
        final eiAt = _findEI(content, dataStart, dict);
        if (eiAt < 0) break;
        final expected = _inlineExpectedRawBytes(dict);
        if (expected != null &&
            dataStart + expected <= eiAt &&
            eiAt - (dataStart + expected) <= 2) {
          dataEnd = dataStart + expected;
        } else {
          // Strip at most a single EOL delimiter before EI, never NUL (0x00)
          // or arbitrary image payload bytes.
          dataEnd = eiAt;
          if (dataEnd - 2 >= dataStart &&
              content[dataEnd - 2] == 0x0D &&
              content[dataEnd - 1] == 0x0A) {
            dataEnd -= 2;
          } else if (dataEnd > dataStart &&
              const {0x09, 0x0A, 0x0D, 0x20}.contains(content[dataEnd - 1])) {
            dataEnd -= 1;
          }
        }
        p.pos = eiAt + 2;
      }
      out.add(InlineImage(tokStart, p.pos, dict,
          Uint8List.fromList(content.sublist(dataStart, dataEnd))));
    } catch (_) {
      break;
    }
  }
  return out;
}

int? _inlineExpectedRawBytes(Map<String, Object?> dict) {
  final f = dict['F'] ?? dict['Filter'];
  if (f != null && (f is! List || f.isNotEmpty)) return null;
  final w = dict['W'] ?? dict['Width'];
  final h = dict['H'] ?? dict['Height'];
  if (w is! int || h is! int || w <= 0 || h <= 0) return null;
  final isMask = dict['IM'] == true || dict['ImageMask'] == true;
  final bpcRaw = dict['BPC'] ?? dict['BitsPerComponent'];
  final bpc = bpcRaw is int ? bpcRaw : (isMask ? 1 : 8);
  int components = 1;
  if (!isMask) {
    final cs = dict['CS'] ?? dict['ColorSpace'];
    final name = cs is PdfName ? cs.value : null;
    components = switch (name) {
      'DeviceRGB' || 'RGB' => 3,
      'DeviceCMYK' || 'CMYK' => 4,
      'DeviceGray' || 'G' || 'Indexed' || 'I' => 1,
      _ => 0,
    };
    if (components == 0) return null;
  }
  final rowBytes = (w * components * bpc + 7) ~/ 8;
  return rowBytes * h;
}

bool _looksLikeContentAfterEI(Uint8List c, int afterEi) {
  var k = afterEi;
  while (k < c.length && _isWhite(c[k])) {
    k++;
  }
  if (k >= c.length) return true;
  // Require printable ASCII PDF content syntax up to the next newline/operator
  // or up to 24 bytes (stopping before any subsequent ID/stream payload).
  final limit = math.min(c.length, k + 24);
  for (var j = k; j < limit; j++) {
    final b = c[j];
    if (b < 0x09 || (b > 0x0D && b < 0x20) || b > 0x7E) return false;
    // If another inline image starts cleanly right after `Q BI ...`, stop
    // before its binary ID stream.
    if (j >= k + 2 && c[j - 2] == 0x49 && c[j - 1] == 0x44 && _isWhite(b)) {
      return true;
    }
  }
  return true;
}

/// Position of the EI operator ending inline image data at [from].
int _findEI(Uint8List c, int from, Map<String, Object?> dict) {
  final expected = _inlineExpectedRawBytes(dict);
  if (expected != null && from + expected + 2 <= c.length) {
    for (var d = 0; d <= 2; d++) {
      final p = from + expected + d;
      if (p + 1 < c.length &&
          c[p] == 0x45 &&
          c[p + 1] == 0x49 &&
          (p + 2 >= c.length || _isWhite(c[p + 2]))) {
        return p;
      }
    }
  }

  var start = from;
  final f = dict['F'] ?? dict['Filter'];
  final first = f is List ? (f.isEmpty ? null : f.first) : f;
  if (first is PdfName &&
      (first.value == 'A85' || first.value == 'ASCII85Decode')) {
    // ASCII85 data ends with "~>".
    for (var i = from; i + 1 < c.length; i++) {
      if (c[i] == 0x7E && c[i + 1] == 0x3E) {
        start = i + 2;
        break;
      }
    }
  } else if (first is PdfName &&
      (first.value == 'AHx' || first.value == 'ASCIIHexDecode')) {
    for (var i = from; i < c.length; i++) {
      if (c[i] == 0x3E) {
        start = i + 1;
        break;
      }
    }
  }
  for (var i = start; i + 1 < c.length; i++) {
    if (c[i] != 0x45 || c[i + 1] != 0x49) continue; // "EI"
    if (i > from && !_isWhite(c[i - 1])) continue;
    if (i + 2 < c.length && !_isWhite(c[i + 2])) continue;
    if (_looksLikeContentAfterEI(c, i + 2)) return i;
  }
  return -1;
}
