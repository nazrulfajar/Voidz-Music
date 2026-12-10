import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/endpoints.dart';

void main() {
  test('production endpoint values are unchanged', () {
    expect(lrclibBaseUrl, 'https://lrclib.net');
    expect(youtubeMusicOrigin, 'https://music.youtube.com');
    expect(youtubeMusicApiBaseUrl, 'https://music.youtube.com/youtubei/v1');
    expect(
      youtubePlayerApiUrl,
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
    );
    expect(youtubeVisitorDataUrl, 'https://www.youtube.com/sw.js_data');
  });

  test('production hosts only appear literally in the endpoints module', () {
    const hosts = ['lrclib.net', 'music.youtube.com', 'www.youtube.com'];
    final offenders = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (path.endsWith('core/constants/endpoints.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//')) continue;
        for (final host in hosts) {
          if (lines[i].contains(host)) {
            offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
          }
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
