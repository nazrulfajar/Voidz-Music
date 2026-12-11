import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Cross-feature import guard for issue #2 (CS-ARCH-01).
///
/// A feature must not import or export another feature: the normalized
/// scan of `lib/` must find zero cross-feature edges. Route shared code
/// through `shared/` or `core/` instead. The composition-root router
/// exception for core -> features is enforced separately in
/// `import_boundaries_test.dart` and is out of scope here.
///
/// This file duplicates the small normalization helper from
/// `import_boundaries_test.dart` on purpose so parallel work on that file
/// does not collide with this guard.

/// Normalizes a package or relative import to a lib-relative path.
String? _normalize(String importer, String uri) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('package:my_music_player/')) {
    return uri.substring('package:my_music_player/'.length);
  }
  if (!uri.startsWith('.')) return null;
  final parts = importer.split('/')..removeLast();
  for (final segment in uri.split('/')) {
    if (segment == '.' || segment.isEmpty) continue;
    if (segment == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(segment);
    }
  }
  return parts.join('/');
}

/// Every URI in import/export directives, including conditional variants
/// (`import 'a.dart' if (dart.library.io) 'b.dart';` yields both).
List<String> _directiveUris(String source) {
  final directive = RegExp(
    r'^\s*(?:import|export)\b[^;]*;',
    multiLine: true,
  );
  final quoted = RegExp(r'''['"]([^'"]+)['"]''');
  return [
    for (final match in directive.allMatches(source))
      for (final uri in quoted.allMatches(match.group(0)!)) uri.group(1)!,
  ];
}

/// Every normalized cross-feature import/export edge in `lib/`.
Set<String> _crossFeatureEdges() {
  final edges = <String>{};
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) =>
          file.path.endsWith('.dart') &&
          !file.path.endsWith('.g.dart') &&
          !file.path.endsWith('.freezed.dart'));
  for (final file in files) {
    final importer = file.path
        .replaceAll(Platform.pathSeparator, '/')
        .substring('lib/'.length);
    if (!importer.startsWith('features/')) continue;
    final sourceFeature = importer.split('/')[1];
    for (final uri in _directiveUris(file.readAsStringSync())) {
      final target = _normalize(importer, uri);
      if (target == null || !target.startsWith('features/')) continue;
      if (target.split('/')[1] == sourceFeature) continue;
      edges.add('$importer -> $target');
    }
  }
  return edges;
}

void main() {
  test('directive parser captures conditional import and export URIs', () {
    final uris = _directiveUris('''
import 'stub.dart' if (dart.library.io) 'io.dart' show X;
export 'stub.dart' if (dart.library.html) 'web.dart';
import 'plain.dart';
''');

    expect(uris, [
      'stub.dart',
      'io.dart',
      'stub.dart',
      'web.dart',
      'plain.dart',
    ]);
  });

  test('normalize resolves relative and package URIs to lib paths', () {
    expect(
      _normalize(
        'features/search/presentation/screens/search_screen.dart',
        '../../../player/presentation/providers/player_controller.dart',
      ),
      'features/player/presentation/providers/player_controller.dart',
    );
    expect(
      _normalize(
        'features/search/presentation/screens/search_screen.dart',
        'package:my_music_player/features/player/di/player_providers.dart',
      ),
      'features/player/di/player_providers.dart',
    );
    expect(_normalize('features/a/a.dart', 'dart:io'), isNull);
    expect(_normalize('features/a/a.dart', 'package:other/x.dart'), isNull);
  });

  test('no cross-feature edges in lib/', () {
    // The scan must really walk lib/: zero edges is the expected result,
    // so guard on the scanned files instead of on the edge count.
    final scanned = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(scanned.length, greaterThan(100), reason: 'scan must find lib/');

    expect(
      _crossFeatureEdges(),
      isEmpty,
      reason: 'cross-feature imports are forbidden (issue #2): route '
          'shared code through shared/ or core/ instead of adding an edge',
    );
  });
}
