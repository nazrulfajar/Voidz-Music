import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart'
    as impl;
import 'package:my_music_player/features/player/di/player_providers.dart'
    as legacy_di;
import 'package:my_music_player/features/player/domain/repositories/track_repository.dart'
    as legacy;
import 'package:my_music_player/features/player/presentation/providers/device_songs_provider.dart'
    as legacy_device;
import 'package:my_music_player/shared/domain/repositories/track_repository.dart';
import 'package:my_music_player/shared/providers/device_songs_provider.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';

class _StubTrackRepository extends Mock implements TrackRepository {}

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('TrackRepository ownership', () {
    test('contract is defined in shared/domain, forwarded by player', () {
      final canonical =
          _read('lib/shared/domain/repositories/track_repository.dart');
      expect(canonical, contains('abstract class TrackRepository'));

      final old = _read(
        'lib/features/player/domain/repositories/track_repository.dart',
      );
      expect(old, isNot(contains('abstract class TrackRepository')));
      expect(
        old,
        contains('shared/domain/repositories/track_repository.dart'),
      );
      expect(old, contains('show TrackRepository'));
    });

    test('single provider identity is defined in shared/providers', () {
      final canonical =
          _read('lib/shared/providers/track_repository_provider.dart');
      expect(canonical, contains('final trackRepositoryProvider'));

      final di = _read('lib/features/player/di/player_providers.dart');
      expect(di, isNot(contains('final trackRepositoryProvider =')));
      expect(di, contains('shared/providers/track_repository_provider.dart'));
      expect(di, contains('show trackRepositoryProvider'));
    });

    test('cache domain callers import the shared contract', () {
      for (final path in [
        'lib/features/cache/domain/usecases/cache_manager.dart',
        'lib/features/cache/domain/usecases/get_cache_stats.dart',
      ]) {
        final source = _read(path);
        expect(
          source,
          contains('shared/domain/repositories/track_repository.dart'),
          reason: path,
        );
        expect(
          source,
          isNot(contains('player/domain/repositories/track_repository')),
          reason: path,
        );
      }
    });

    test('cache DI/data and player same-feature consumers use shared', () {
      const expected = <String, List<String>>{
        'lib/features/cache/di/cache_providers.dart': [
          'shared/providers/track_repository_provider.dart',
        ],
        'lib/features/cache/data/datasources/cache_download_service.dart': [
          'shared/providers/track_repository_provider.dart',
        ],
        'lib/features/cache/data/datasources/thumbnail_upgrade_service.dart': [
          'shared/domain/repositories/track_repository.dart',
          'shared/providers/track_repository_provider.dart',
        ],
        'lib/features/player/data/repositories/'
            'track_repository_impl.dart': [
          'shared/domain/repositories/track_repository.dart',
        ],
        'lib/features/player/presentation/providers/'
            'track_stream_resolver.dart': [
          'shared/domain/repositories/track_repository.dart',
        ],
        'lib/features/player/presentation/providers/'
            'play_history_recorder.dart': [
          'shared/domain/repositories/track_repository.dart',
        ],
        'lib/shared/providers/device_songs_provider.dart': [
          'track_repository_provider.dart',
          '../data/datasources/local_audio_datasource.dart',
        ],
        'lib/features/player/presentation/providers/'
            'device_songs_provider.dart': [
          'shared/providers/device_songs_provider.dart',
        ],
      };
      const forbidden = <String, List<String>>{
        'lib/features/cache/di/cache_providers.dart': [
          'player/di/player_providers.dart',
        ],
        'lib/features/cache/data/datasources/cache_download_service.dart': [
          'player/di/player_providers.dart',
        ],
        'lib/features/cache/data/datasources/thumbnail_upgrade_service.dart': [
          'player/di/player_providers.dart',
          'player/domain/repositories/track_repository.dart',
        ],
        'lib/features/player/data/repositories/'
            'track_repository_impl.dart': [
          "import '../../domain/repositories/track_repository.dart';",
        ],
        'lib/features/player/presentation/providers/'
            'track_stream_resolver.dart': [
          "import '../../domain/repositories/track_repository.dart';",
        ],
        'lib/features/player/presentation/providers/'
            'play_history_recorder.dart': [
          "import '../../domain/repositories/track_repository.dart';",
        ],
      };
      expected.forEach((path, imports) {
        final source = _read(path);
        for (final uri in imports) {
          expect(source, contains(uri), reason: '$path should import $uri');
        }
        for (final bad in forbidden[path] ?? const <String>[]) {
          expect(source, isNot(contains(bad)),
              reason: '$path must not import $bad');
        }
      });
    });

    test('device scan seam is defined in shared, forwarded by player', () {
      final canonical =
          _read('lib/shared/providers/device_songs_provider.dart');
      expect(canonical, contains('final deviceSongsProvider'));
      expect(canonical, contains('final deviceScanControllerProvider'));
      expect(canonical, contains('final devicePermissionStatusProvider'));
      expect(canonical, contains('final localAudioDataSourceProvider'));
      expect(canonical, isNot(contains('features/')));

      final shim = _read(
        'lib/features/player/presentation/providers/device_songs_provider.dart',
      );
      expect(
        shim,
        contains('shared/providers/device_songs_provider.dart'),
      );
      expect(shim, isNot(contains('final deviceSongsProvider')));

      final di = _read('lib/features/player/di/player_providers.dart');
      expect(di, isNot(contains('final localAudioDataSourceProvider')));

      for (final path in [
        'lib/features/library/presentation/screens/device_songs_screen.dart',
        'lib/features/library/presentation/screens/library_screen.dart',
        'lib/features/library/presentation/providers/playlist_provider.dart',
      ]) {
        final source = _read(path);
        expect(
          source,
          contains('shared/providers/device_songs_provider.dart'),
          reason: path,
        );
        expect(
          source,
          isNot(
            contains(
              'player/presentation/providers/device_songs_provider.dart',
            ),
          ),
          reason: path,
        );
      }
    });

    test('composition root imports the shared provider', () {
      expect(
        _read('lib/main.dart'),
        contains('shared/providers/track_repository_provider.dart'),
      );
    });
  });

  group('TrackRepository provider identity', () {
    test('legacy type path is the shared type', () {
      final TrackRepository repository = _StubTrackRepository();
      final legacy.TrackRepository legacyRepository = repository;

      expect(legacyRepository, isA<TrackRepository>());
    });

    test('all public paths resolve to one provider identity', () {
      expect(
        identical(
          trackRepositoryProvider,
          legacy_di.trackRepositoryProvider,
        ),
        isTrue,
      );
      expect(
        identical(trackRepositoryProvider, impl.trackRepositoryProvider),
        isTrue,
      );
    });

    test('override via shared provider is seen through legacy paths', () {
      final stub = _StubTrackRepository();
      final container = ProviderContainer(
        overrides: [trackRepositoryProvider.overrideWithValue(stub)],
      );
      addTearDown(container.dispose);

      expect(container.read(trackRepositoryProvider), same(stub));
      expect(container.read(legacy_di.trackRepositoryProvider), same(stub));
      expect(container.read(impl.trackRepositoryProvider), same(stub));
    });

    test('player path forwards the shared device-scan identities', () {
      expect(
        identical(legacy_device.deviceSongsProvider, deviceSongsProvider),
        isTrue,
      );
      expect(
        identical(
          legacy_device.deviceScanControllerProvider,
          deviceScanControllerProvider,
        ),
        isTrue,
      );
      expect(
        identical(
          legacy_device.devicePermissionStatusProvider,
          devicePermissionStatusProvider,
        ),
        isTrue,
      );
      expect(
        identical(
          legacy_device.localAudioDataSourceProvider,
          localAudioDataSourceProvider,
        ),
        isTrue,
      );
    });

    test('unoverridden provider keeps the composition-root error', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(trackRepositoryProvider),
        throwsA(
          isA<UnimplementedError>().having(
            (e) => e.message,
            'message',
            contains('must be overridden'),
          ),
        ),
      );
    });
  });
}
