import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const manifestPath = 'android/app/src/main/AndroidManifest.xml';
  const configPath = 'android/app/src/main/res/xml/network_security_config.xml';

  test('manifest does not allow cleartext traffic globally', () {
    final manifest = File(manifestPath).readAsStringSync();
    expect(manifest, isNot(contains('usesCleartextTraffic="true"')));
  });

  test('manifest references the network security config', () {
    final manifest = File(manifestPath).readAsStringSync();
    expect(
      manifest,
      contains('android:networkSecurityConfig="@xml/network_security_config"'),
    );
  });

  test('cleartext is denied by default and allowed only for loopback', () {
    final config = File(configPath).readAsStringSync();
    expect(config, contains('cleartextTrafficPermitted="false"'));
    final domains = RegExp(r'<domain[^>]*>([^<]+)</domain>')
        .allMatches(config)
        .map((match) => match.group(1))
        .toList();
    expect(domains, unorderedEquals(['127.0.0.1', 'localhost']));
  });
}
