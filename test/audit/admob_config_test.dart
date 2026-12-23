import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ADMOB-1: production config holds real, consistent AdMob IDs', () {
    final cfg = jsonDecode(File('config/admob.prod.json').readAsStringSync())
        as Map<String, dynamic>;
    expect(cfg['ENV'], 'prod');

    final appId = cfg['ADMOB_APP_ID'] as String;
    final pub = RegExp(r'^ca-app-pub-(\d{16})~\d+$').firstMatch(appId);
    expect(pub, isNotNull, reason: 'App ID format ca-app-pub-<16 digits>~<id>');
    final publisher = pub!.group(1)!;

    for (final key in [
      'ADMOB_BANNER_ID',
      'ADMOB_INTERSTITIAL_ID',
      'ADMOB_REWARDED_ID',
      'ADMOB_APP_OPEN_ID',
      'ADMOB_NATIVE_ID',
      'ADMOB_REWARDED_INTERSTITIAL_ID',
    ]) {
      final id = cfg[key] as String;
      expect(id, matches(RegExp('^ca-app-pub-$publisher/\\d+\$')),
          reason: '$key must be an ad unit of the same publisher');
      expect(id, isNot(startsWith('ca-app-pub-3940256099942544')),
          reason: '$key must not be a Google test unit');
    }

    final adsTxt = File('config/app-ads.txt').readAsStringSync();
    expect(adsTxt, contains('pub-$publisher, DIRECT, f08c47fec0942fa0'));
  });
}
