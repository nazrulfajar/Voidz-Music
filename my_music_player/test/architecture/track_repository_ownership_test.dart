import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/shared/domain/entities/cache_stats.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/domain/repositories/track_repository.dart';
import 'package:my_music_player/shared/playback/player_state.dart';
import 'package:my_music_player/shared/providers/cache_stats_provider.dart';
import 'package:my_music_player/shared/providers/device_songs_provider.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';

class _StubTrackRepository extends Mock implements TrackRepository {}

/// Legacy forwarding paths removed once every consumer migrated to the
/// canonical shared seams. None of these files may come back.
const _legacyFiles = [
  'lib/features/player/domain/repositories/track_repository.dart',
  'lib/features/player/presentation/providers/device_songs_provider.dart',
  'lib/features/player/presentation/providers/player_state.dart',
  'lib/features/settings/domain/entities/app_settings.dart',
  'lib/features/cache/domain/entities/cache_stats.dart',
  'lib/features/cache/presentation/providers/cache_stats_provider.dart',
];

const _legacyImportFragments = [
  'player/domain/repositories/track_repository',
  'player/presentation/providers/device_songs_provider',
  'player/presentation/providers/player_state',
  'settings/domain/entities/app_settings',
  'cache/domain/entities/cache_stats',
  'cache/presentation/providers/cache_stats_provider',
];

void main() {
  group('shared seam ownership', () {
    test('canonical imports compile and share one TrackRepository type', () {
      final TrackRepository repository = _StubTrackRepository();
      final PlayerState state = PlayerState();
      const stats = CacheStats(
        totalCachedTracks: 0,
        totalCacheSizeBytes: 0,
        maxCacheSizeBytes: 0,
        usagePercentage: 0,
        pinnedTrackIds: [],
      );

      expect(repository, isA<TrackRepository>());
      expect(state.currentTrack, isNull);
      expect(stats.totalCachedTracks, 0);
    });

    test('one provider identity: shared override is the read value', () {
      final stub = _StubTrackRepository();
      final container = ProviderContainer(
        overrides: [trackRepositoryProvider.overrideWithValue(stub)],
      );
      addTearDown(container.dispose);

      expect(container.read(trackRepositoryProvider), same(stub));
    });

    test('device scan and cache stats providers are live shared seams',
        () async {
      const track = Track(
        sourceId: 't1',
        title: 'Track 1',
        durationMs: 1000,
        source: TrackSource.youtube,
      );
      const stats = CacheStats(
        totalCachedTracks: 1,
        totalCacheSizeBytes: 10,
        maxCacheSizeBytes: 100,
        usagePercentage: 0.1,
        pinnedTrackIds: [],
      );
      final container = ProviderContainer(
        overrides: [
          deviceSongsProvider.overrideWith((ref) async => [track]),
          cacheStatsProvider.overrideWith((ref) async => stats),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(deviceSongsProvider.future), [track]);
      expect(await container.read(cacheStatsProvider.future), same(stats));
    });

    test('unoverridden provider keeps the composition-root error', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(trackRepositoryProvider),
        throwsA(
          isA<ProviderException>().having(
              (e) => e.exception,
              'cause',
              isA<UnimplementedError>().having(
                (e) => e.message,
                'message',
                contains('must be overridden'),
              )),
        ),
      );
    });

    test('legacy forwarding files are absent', () {
      for (final path in _legacyFiles) {
        expect(File(path).existsSync(), isFalse, reason: path);
      }
    });

    test('no lib file imports a legacy path', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.endsWith('.g.dart')) continue;
        final source = entity.readAsStringSync();
        for (final fragment in _legacyImportFragments) {
          if (source.contains(fragment)) {
            offenders.add('${entity.path} -> $fragment');
          }
        }
      }
      expect(offenders, isEmpty);
    });
  });
}
