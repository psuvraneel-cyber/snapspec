// Shared helpers for the SnapSpec benchmark harness.
//
// Run with:  flutter test test/benchmark --tags benchmark
// Inputs come from tool/benchmark/corpus (python -P tool/benchmark/make_corpus.py).
// Outputs go to build/benchmark/<tool>/ with one CSV per tool.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

final String repoRoot = Directory.current.path.replaceAll('\\', '/');

String corpusPath(String rel) => '$repoRoot/tool/benchmark/corpus/$rel';

Uint8List corpus(String rel) => File(corpusPath(rel)).readAsBytesSync();

bool corpusExists(String rel) => File(corpusPath(rel)).existsSync();

Directory outDir(String tool) =>
    Directory('$repoRoot/build/benchmark/$tool')..createSync(recursive: true);

String writeOut(String tool, String name, List<int> bytes) {
  final f = File('${outDir(tool).path}/$name');
  f.writeAsBytesSync(bytes, flush: true);
  return f.path;
}

/// Appends rows and writes `<tool>/<name>.csv` on [save].
class Csv {
  final String tool, name;
  final List<String> header;
  final List<List<Object?>> rows = [];
  Csv(this.tool, this.name, this.header);

  void add(Map<String, Object?> row) =>
      rows.add([for (final h in header) row[h]]);

  static String _cell(Object? v) {
    final s = v == null ? '' : v.toString();
    return s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  void save() {
    final b = StringBuffer()..writeln(header.join(','));
    for (final r in rows) {
      b.writeln(r.map(_cell).join(','));
    }
    File('${outDir(tool).path}/$name.csv').writeAsStringSync(b.toString());
  }
}

/// Runs [f] [runs] times; returns the last result and the median time (ms).
Future<(T, int)> timed<T>(Future<T> Function() f, {int runs = 3}) async {
  final times = <int>[];
  late T last;
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    last = await f();
    sw.stop();
    times.add(sw.elapsedMilliseconds);
  }
  times.sort();
  return (last, times[times.length ~/ 2]);
}

/// Outcome of running [f] on a bad input: message, crash or hang.
Future<Map<String, Object?>> robust(
    String tool, String input, Future<Object?> Function() f,
    {Duration limit = const Duration(seconds: 30)}) async {
  final sw = Stopwatch()..start();
  try {
    final r = await f().timeout(limit);
    return {
      'tool': tool,
      'input': input,
      'outcome': 'returned',
      'detail': r is Uint8List ? '${r.length} bytes' : '$r',
      'ms': sw.elapsedMilliseconds,
    };
  } on TimeoutException {
    return {
      'tool': tool,
      'input': input,
      'outcome': 'HANG(>${limit.inSeconds}s)',
      'detail': '',
      'ms': sw.elapsedMilliseconds,
    };
  } catch (e) {
    return {
      'tool': tool,
      'input': input,
      'outcome': 'error',
      'type': e.runtimeType.toString(),
      'detail': _msg(e),
      'ms': sw.elapsedMilliseconds,
    };
  }
}

String _msg(Object e) {
  try {
    final m = (e as dynamic).message;
    if (m is String) return m;
  } catch (_) {}
  return e.toString();
}

Object? readJson(String rel) =>
    jsonDecode(File(corpusPath(rel)).readAsStringSync());

/// Benchmarks only run when asked (SNAPSPEC_BENCH=1) and the corpus exists,
/// so the normal `flutter test` suite skips them.
bool get benchEnabled =>
    Platform.environment['SNAPSPEC_BENCH'] == '1' &&
    File(corpusPath('manifest.json')).existsSync();

/// Call first in main(); returns true when the file should stop here.
bool skipUnlessEnabled() {
  if (benchEnabled) return false;
  test('benchmark disabled', () {},
      skip: 'Set SNAPSPEC_BENCH=1 and generate the corpus to run benchmarks');
  return true;
}
