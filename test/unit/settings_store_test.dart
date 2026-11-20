import 'dart:io';

import 'package:document_shrinking/core/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('file settings store round-trips and merges values', () async {
    final dir = Directory.systemTemp.createTempSync('settings_unit_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = SettingsStore(dir: () async => dir);
    expect(await store.load(), isEmpty);
    await store.save({'theme_mode': 'dark'});
    await store.save({'high_contrast': true});
    expect(await store.load(), {'theme_mode': 'dark', 'high_contrast': true});
  });

  test('memory settings store keeps values without file I/O', () async {
    final store = MemorySettingsStore({'theme_mode': 'light'});
    await store.save({'theme_mode': 'dark'});
    expect(store.values['theme_mode'], 'dark');
  });
}
