import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards against escaped interpolation in log/failure messages.
///
/// A literal `\${...}` in a Dart string never interpolates, so the original
/// cause silently disappears from the message. Generated sources are skipped.
void main() {
  test('lib has no escaped interpolation in messages', () {
    final pattern = RegExp(r'\\\$(e|\{)');
    final offenders = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('.g.dart') ||
          entity.path.endsWith('.freezed.dart')) {
        continue;
      }
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (pattern.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
