/// Parses page selections typed by people, such as `1-3, 5, 8-`.
///
/// Pages are 1-based in the text and 0-based in the result. Order is kept as
/// typed (so `3, 1` reorders), duplicates are removed, and every number is
/// checked against [pageCount].
class PageRanges {
  PageRanges._();

  /// Returns 0-based page indexes, or throws [FormatException] with a
  /// message that can be shown to the user as-is.
  static List<int> parse(String input, int pageCount) {
    if (pageCount <= 0) {
      throw const FormatException('This PDF has no pages.');
    }
    final text = input.replaceAll(' ', '').replaceAll('–', '-');
    if (text.isEmpty) {
      throw const FormatException('Enter the pages you want, e.g. 1-3, 5');
    }
    final out = <int>[];
    final seen = <int>{};
    for (final part in text.split(',')) {
      if (part.isEmpty) continue;
      final dash = part.indexOf('-');
      int from, to;
      if (dash < 0) {
        from = to = _page(part, pageCount);
      } else {
        if (part.indexOf('-', dash + 1) >= 0) {
          throw FormatException('"$part" is not a valid range.');
        }
        final a = part.substring(0, dash);
        final b = part.substring(dash + 1);
        from = a.isEmpty ? 1 : _page(a, pageCount);
        to = b.isEmpty ? pageCount : _page(b, pageCount);
        if (from > to) {
          throw FormatException('"$part" goes backwards. Use $to-$from.');
        }
      }
      for (var p = from; p <= to; p++) {
        if (seen.add(p)) out.add(p - 1);
      }
    }
    if (out.isEmpty) {
      throw const FormatException('Enter the pages you want, e.g. 1-3, 5');
    }
    return out;
  }

  static int _page(String s, int pageCount) {
    final n = int.tryParse(s);
    if (n == null) throw FormatException('"$s" is not a page number.');
    if (n < 1 || n > pageCount) {
      throw FormatException(
          'Page $n doesn\'t exist. This PDF has $pageCount page${pageCount == 1 ? '' : 's'}.');
    }
    return n;
  }

  /// Splits [pageCount] pages into chunks of [every] pages (last one may be
  /// shorter). Returns 0-based index lists.
  static List<List<int>> chunks(int pageCount, int every) {
    if (every <= 0) throw const FormatException('Enter a number above 0.');
    return [
      for (var s = 0; s < pageCount; s += every)
        [for (var i = s; i < s + every && i < pageCount; i++) i],
    ];
  }

  /// "1-3, 5" style label for 0-based [pages] (for file names and messages).
  static String label(List<int> pages) {
    if (pages.isEmpty) return '';
    final parts = <String>[];
    var start = pages.first, prev = pages.first;
    void flush() =>
        parts.add(start == prev ? '${start + 1}' : '${start + 1}-${prev + 1}');
    for (final p in pages.skip(1)) {
      if (p == prev + 1) {
        prev = p;
      } else {
        flush();
        start = prev = p;
      }
    }
    flush();
    return parts.join(', ');
  }
}
