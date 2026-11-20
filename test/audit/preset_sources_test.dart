import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Official hosts a preset may cite. `cdnbbsr.s3waas.gov.in` is the
/// Government of India (S3WaaS / NIC) file host that neet.nta.nic.in and
/// jeemain.nta.nic.in link their Information Bulletins to.
const officialHosts = {
  'ssc.gov.in',
  'upsc.gov.in',
  'www.upsc.gov.in',
  'ibps.in',
  'www.ibps.in',
  'nta.ac.in',
  'neet.nta.nic.in',
  'jeemain.nta.nic.in',
  'cdnbbsr.s3waas.gov.in',
  'tin.tin.proteantech.in',
  'onlineservices.proteantech.in',
  'www.pan.utiitsl.com',
  'www.passportindia.gov.in',
};

void main() {
  test('every verified preset cites an official https source, not future-dated',
      () {
    final presets = (jsonDecode(
                File('assets/presets/portal_specs_v1.json').readAsStringSync())
            as List)
        .cast<Map<String, dynamic>>();
    final verified = presets.where((p) => p['last_verified'] != null).toList();
    expect(verified, isNotEmpty);
    final today = DateTime.now();
    for (final p in verified) {
      final id = p['preset_id'];
      final url = Uri.parse(p['source_url'] as String);
      expect(url.scheme, 'https', reason: '$id source must be https');
      expect(officialHosts, contains(url.host),
          reason: '$id cites ${url.host}, which is not an official host');
      final date = DateTime.parse(p['last_verified'] as String);
      expect(date.isAfter(today), isFalse, reason: '$id date is in the future');
      expect((p['min_size_kb'] as num) < (p['max_size_kb'] as num), isTrue,
          reason: '$id KB window');
    }
  });
}
