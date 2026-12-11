import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Cross-feature import ratchet for issue #2 (CS-ARCH-01).
///
/// A feature must not import another feature. The directed edges in
/// `_baselineEdges` are the pre-existing debt at the baseline commit; this
/// test is a ratchet, not zero debt: any *new* normalized edge fails, while
/// removing an edge (actual is a subset of baseline) passes without
/// updating this file. Blanket per-feature exceptions are intentionally
/// absent: every allowed edge is pinned file-to-file. The composition-root
/// router exception for core -> features is enforced separately in
/// `import_boundaries_test.dart` and is out of scope here.
///
/// This file duplicates the small normalization helper from
/// `import_boundaries_test.dart` on purpose so parallel work on that file
/// does not collide with this guard.

/// The 58 directed cross-feature edges present at baseline commit
/// `7caed7d` (`integration/github-2-6` when this ratchet was added).
/// Removing one is fine and needs no update here; adding any edge not
/// listed here fails the ratchet above.
const Set<String> _baselineEdges = {
  'features/browse/presentation/providers/browse_provider.dart -> '
      'features/player/di/player_providers.dart',
  'features/browse/presentation/screens/album_screen.dart -> '
      'features/library/presentation/widgets/add_to_playlist_sheet.dart',
  'features/browse/presentation/screens/album_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/browse/presentation/screens/artist_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/browse/presentation/screens/browse_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/browse/presentation/screens/playlist_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/cache/data/datasources/cache_download_service.dart -> '
      'features/library/presentation/providers/downloaded_provider.dart',
  'features/cache/data/datasources/cache_download_service.dart -> '
      'features/lyrics/di/lyrics_providers.dart',
  'features/cache/data/datasources/cache_download_service.dart -> '
      'features/player/di/player_providers.dart',
  'features/cache/data/datasources/cache_download_service.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/cache/data/datasources/cache_maintenance.dart -> '
      'features/settings/data/models/app_settings_model.dart',
  'features/cache/data/datasources/thumbnail_upgrade_service.dart -> '
      'features/player/di/player_providers.dart',
  'features/cache/data/datasources/thumbnail_upgrade_service.dart -> '
      'features/player/domain/repositories/track_repository.dart',
  'features/cache/di/cache_providers.dart -> '
      'features/player/di/player_providers.dart',
  'features/cache/di/cache_providers.dart -> '
      'features/settings/presentation/providers/settings_provider.dart',
  'features/cache/domain/usecases/cache_manager.dart -> '
      'features/player/domain/repositories/track_repository.dart',
  'features/cache/domain/usecases/get_cache_stats.dart -> '
      'features/player/domain/repositories/track_repository.dart',
  'features/cache/presentation/providers/cache_stats_provider.dart -> '
      'features/player/di/player_providers.dart',
  'features/cache/presentation/providers/cache_stats_provider.dart -> '
      'features/settings/presentation/providers/settings_provider.dart',
  'features/home/presentation/providers/home_provider.dart -> '
      'features/player/di/player_providers.dart',
  'features/home/presentation/providers/mood_mix_provider.dart -> '
      'features/player/di/player_providers.dart',
  'features/home/presentation/screens/daily_mix_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/home/presentation/screens/home_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/home/presentation/screens/home_screen.dart -> '
      'features/player/presentation/providers/player_progress_provider.dart',
  'features/library/presentation/providers/downloaded_provider.dart -> '
      'features/player/di/player_providers.dart',
  'features/library/presentation/providers/playlist_provider.dart -> '
      'features/player/presentation/providers/device_songs_provider.dart',
  'features/library/presentation/screens/device_songs_screen.dart -> '
      'features/player/presentation/providers/device_songs_provider.dart',
  'features/library/presentation/screens/device_songs_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/library/presentation/screens/downloaded_screen.dart -> '
      'features/cache/domain/usecases/cache_manager.dart',
  'features/library/presentation/screens/downloaded_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/library/presentation/screens/library_screen.dart -> '
      'features/cache/presentation/providers/cache_stats_provider.dart',
  'features/library/presentation/screens/library_screen.dart -> '
      'features/player/presentation/providers/device_songs_provider.dart',
  'features/library/presentation/screens/library_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/library/presentation/screens/playlist_detail_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/library/presentation/screens/recently_played_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/library/presentation/widgets/device_songs_content_sliver.dart -> '
      'features/player/presentation/providers/player_state.dart',
  'features/library/presentation/widgets/device_songs_options_sheet.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/lyrics/presentation/providers/lyrics_provider.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/lyrics/presentation/widgets/lyrics_view.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/lyrics/presentation/widgets/lyrics_view.dart -> '
      'features/player/presentation/providers/player_progress_provider.dart',
  'features/player/domain/cache/cache_target_planner.dart -> '
      'features/cache/domain/cache_policy.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/cache/data/datasources/cache_download_service.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/cache/domain/cache_policy.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/home/presentation/providers/home_provider.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/library/di/library_providers.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/library/presentation/providers/playlist_detail_provider.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/library/presentation/providers/playlist_provider.dart',
  'features/player/presentation/providers/player_controller.dart -> '
      'features/settings/presentation/providers/settings_provider.dart',
  'features/player/presentation/screens/player_screen.dart -> '
      'features/library/presentation/widgets/add_to_playlist_sheet.dart',
  'features/recap/data/repositories/recap_repository.dart -> '
      'features/library/data/models/play_history_model.dart',
  'features/recap/presentation/screens/recap_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/search/presentation/screens/search_screen.dart -> '
      'features/player/presentation/providers/player_controller.dart',
  'features/settings/presentation/providers/settings_provider.dart -> '
      'features/cache/di/cache_providers.dart',
  'features/settings/presentation/providers/settings_provider.dart -> '
      'features/library/presentation/providers/downloaded_provider.dart',
  'features/settings/presentation/providers/settings_provider.dart -> '
      'features/player/di/player_providers.dart',
  'features/settings/presentation/screens/settings_screen.dart -> '
      'features/cache/presentation/providers/cache_stats_provider.dart',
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

/// Edges present in [actual] but not in [baseline].
Set<String> _newEdges(Set<String> actual, Set<String> baseline) =>
    actual.difference(baseline);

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

  test('ratchet allows removals but rejects new edges', () {
    const baseline = {'features/a/a.dart -> features/b/b.dart'};
    expect(
      _newEdges(const <String>{}, baseline),
      isEmpty,
      reason: 'removing an edge must not fail the ratchet',
    );
    expect(
      _newEdges(
        {'features/a/a.dart -> features/b/b.dart'},
        baseline,
      ),
      isEmpty,
    );
    expect(
      _newEdges(
        {'features/a/a.dart -> features/c/c.dart'},
        baseline,
      ),
      {'features/a/a.dart -> features/c/c.dart'},
    );
  });

  test('no new cross-feature edges beyond the pinned baseline', () {
    // The scan must really walk lib/: zero edges is a valid result now
    // that the last cross-feature edges are gone, so guard on the
    // scanned files instead of on the edge count.
    final scanned = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(scanned.length, greaterThan(100), reason: 'scan must find lib/');

    final edges = _crossFeatureEdges();
    expect(
      _newEdges(edges, _baselineEdges),
      isEmpty,
      reason: 'cross-feature imports ratchet (issue #2): route new shared '
          'code through shared/ or core/ instead of adding an edge; update '
          '_baselineEdges only when deliberately accepting a new edge',
    );
  });
}
