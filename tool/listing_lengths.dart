// Counts characters per Play listing field in store_assets/play_listing.md.
// Run: dart run tool/listing_lengths.dart   (exit code 1 if a limit fails)
import 'dart:io';

void main() {
  final text = File('store_assets/play_listing.md')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');
  const limits = {
    'app_name': 30,
    'short_description': 80,
    'full_description': 4000,
    'whats_new': 500,
  };
  var ok = true;
  limits.forEach((field, max) {
    final begin = '<!-- BEGIN $field -->\n';
    final end = '\n<!-- END $field -->';
    final a = text.indexOf(begin);
    final b = a < 0 ? -1 : text.indexOf(end, a + begin.length);
    if (a < 0 || b < 0) {
      stdout.writeln('$field: MISSING');
      ok = false;
      return;
    }
    final n = text.substring(a + begin.length, b).runes.length;
    final pass = n > 0 && n <= max;
    ok &= pass;
    stdout.writeln('$field: $n / $max ${pass ? 'PASS' : 'FAIL'}');
  });
  exitCode = ok ? 0 : 1;
}
