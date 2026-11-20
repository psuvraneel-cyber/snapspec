/// Small text formatters shared across screens.
library;

/// "Photograph (JPG, 20-50 KB)" -> "Photograph".
String shortSlotName(String slotName) {
  final paren = slotName.indexOf(' (');
  return paren > 0 ? slotName.substring(0, paren) : slotName;
}

String _two(int v) => v.toString().padLeft(2, '0');

/// DD-MM-YYYY (the format Indian exam portals print on photos).
String formatDdMmYyyy(DateTime d) =>
    '${_two(d.day)}-${_two(d.month)}-${d.year}';

/// DD-MM-YYYY HH:MM (Vault history).
String formatDdMmYyyyHhMm(DateTime d) =>
    '${formatDdMmYyyy(d)} ${_two(d.hour)}:${_two(d.minute)}';
