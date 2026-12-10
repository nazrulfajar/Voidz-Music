import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One normalized import edge inside `lib/`.
class _Import {
  const _Import(this.importer, this.uri, this.target);

  /// lib-relative path of the importing file.
  final String importer;

  /// Raw URI as written in the source (`dart:io`, `package:...`, `../...`).
  final String uri;

  /// lib-relative path the import resolves to, or null for `dart:`/external.
  final String? target;
}

/// Presentation files that may still import a data implementation.
///
/// Wave A moved every provider definition into feature DI modules. These
/// entries are type-only imports (or a file owned by another session) and are
/// scheduled to shrink to zero in wave B (T09B).
/// Cross-layer edges from `shared/` into `features/` that are still open.
///
/// The add-to-playlist sheet is consumed by `queue_view.dart`, which another
/// session owns, so the sheet cannot move behind a shared interface yet. The
/// exception is pinned edge by edge: it may not grow, and it disappears once
/// queue_view can be touched.
const Set<String> _sharedFeatureAllowlist = {
  'shared/widgets/add_to_playlist_sheet.dart -> '
      'features/library/presentation/providers/playlist_provider.dart',
  'shared/widgets/add_to_playlist_sheet.dart -> '
      'features/library/di/library_providers.dart',
  'shared/widgets/add_to_playlist_sheet.dart -> '
      'features/library/presentation/widgets/create_playlist_dialog.dart',
};

const Set<String> _presentationDataImplAllowlist = {
  // PlayerController takes the audio/cache services by type; splitting the
  // controller is wave B.
  'features/player/presentation/providers/player_controller.dart',
  'features/player/presentation/providers/sleep_timer_provider.dart',
  // queue_view.dart is dirty in another worktree and must not be touched.
  'features/player/presentation/widgets/queue_view.dart',
};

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

/// Every import/export edge of the non-generated library sources.
List<_Import> _imports() {
  final regex = RegExp(
    r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );
  final result = <_Import>[];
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
    for (final match in regex.allMatches(file.readAsStringSync())) {
      final uri = match.group(1)!;
      result.add(_Import(importer, uri, _normalize(importer, uri)));
    }
  }
  return result;
}

bool _isFeature(String path) => path.startsWith('features/');

bool _isDataImplementation(String path) {
  return RegExp(r'^features/[^/]+/data/(?:.*_impl\.dart|datasources/)')
      .hasMatch(path);
}

void main() {
  late List<_Import> imports;

  setUpAll(() {
    imports = _imports();
  });

  test('scans the real library sources', () {
    expect(imports.length, greaterThan(100));
  });

  test('core imports no feature outside the composition-root router', () {
    final violations = imports
        .where((edge) =>
            edge.importer.startsWith('core/') &&
            !edge.importer.startsWith('core/router/') &&
            edge.target != null &&
            _isFeature(edge.target!))
        .map((edge) => '${edge.importer} -> ${edge.target}')
        .toList();

    expect(
      violations,
      isEmpty,
      reason: 'core must stay feature-agnostic; the router is the only '
          'documented composition-root exception',
    );
  });

  test('domain imports neither data nor presentation', () {
    final violations = imports
        .where((edge) =>
            RegExp(r'^features/[^/]+/domain/').hasMatch(edge.importer) &&
            edge.target != null &&
            (edge.target!.contains('/data/') ||
                edge.target!.contains('/presentation/')))
        .map((edge) => '${edge.importer} -> ${edge.target}')
        .toList();

    expect(violations, isEmpty);
  });

  test('presentation imports data implementations only from the allowlist', () {
    final importers = imports
        .where((edge) =>
            edge.importer.contains('/presentation/') &&
            edge.target != null &&
            _isDataImplementation(edge.target!))
        .map((edge) => edge.importer)
        .toSet();

    expect(
      importers,
      equals(_presentationDataImplAllowlist),
      reason: 'update the allowlist only when the debt is paid or a new '
          'documented exception appears',
    );
  });

  test('shared imports features only through the named exception', () {
    final edges = imports
        .where((edge) =>
            edge.importer.startsWith('shared/') &&
            edge.target != null &&
            _isFeature(edge.target!))
        .map((edge) => '${edge.importer} -> ${edge.target}')
        .toSet();

    expect(
      edges,
      equals(_sharedFeatureAllowlist),
      reason: 'shared must depend on core/, never on a feature. The pinned '
          'add-to-playlist edges exist only because queue_view.dart is '
          'off-limits; do not widen them.',
    );
  });

  test('nothing imports the player track mapper from outside its seam', () {
    final violations = imports
        .where((edge) =>
            edge.target == 'features/player/data/mappers/track_mapper.dart')
        .map((edge) => '${edge.importer} -> ${edge.target}')
        .toList();

    expect(
      violations,
      isEmpty,
      reason: 'Track is a shared seam entity: its mapper lives in '
          'shared/data/mappers/track_mapper.dart',
    );
  });

  test('domain imports no dart:io', () {
    final violations = imports
        .where((edge) =>
            edge.uri == 'dart:io' &&
            RegExp(r'^features/[^/]+/domain/').hasMatch(edge.importer))
        .map((edge) => '${edge.importer} -> ${edge.uri}')
        .toList();

    expect(
      violations,
      isEmpty,
      reason: 'domain describes policy; file access is a data-layer adapter',
    );
  });
}
