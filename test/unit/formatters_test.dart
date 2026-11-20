import 'package:document_shrinking/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shortSlotName drops the bracketed spec', () {
    expect(shortSlotName('Photograph (JPG, 20-50 KB)'), 'Photograph');
    expect(shortSlotName('Signature'), 'Signature');
    expect(shortSlotName('(odd) name'), '(odd) name');
  });

  test('dates are DD-MM-YYYY with zero padding', () {
    final d = DateTime(2026, 3, 7, 9, 5);
    expect(formatDdMmYyyy(d), '07-03-2026');
    expect(formatDdMmYyyyHhMm(d), '07-03-2026 09:05');
  });
}
