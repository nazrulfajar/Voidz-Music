import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/shared/domain/entities/cache_stats.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/shared/providers/cache_stats_provider.dart';
import 'package:my_music_player/features/library/presentation/providers/downloaded_provider.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/features/settings/di/settings_providers.dart';
import 'package:my_music_player/features/settings/domain/repositories/settings_repository.dart';
import 'package:my_music_player/features/settings/presentation/providers/settings_provider.dart'
    show SettingsController, settingsControllerProvider;
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/features/settings/presentation/screens/settings_screen.dart';
import 'package:my_music_player/main.dart' show cacheMaintenanceOverride;
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/domain/repositories/cache_maintenance.dart';
import 'package:my_music_player/shared/providers/cache_maintenance_provider.dart';
import 'package:my_music_player/shared/providers/cache_revision_provider.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

class _MockSettingsRepository extends Mock implements SettingsRepository {}

class _FakeCacheMaintenance implements CacheMaintenance {
  Either<Failure, void> clearResult = const Right(null);
  Object? error;
  int clearCalls = 0;
  int removeCalls = 0;

  @override
  Future<Either<Failure, void>> clearUnpinnedCache() async {
    clearCalls++;
    final e = error;
    if (e != null) throw e;
    return clearResult;
  }

  @override
  Future<Either<Failure, bool>> removeCachedTrack(Track track) async {
    removeCalls++;
    return const Right(true);
  }
}

class _ResultSettingsController extends Fake implements SettingsController {
  _ResultSettingsController(this.result);

  Either<Failure, void> result;
  int clearCalls = 0;

  @override
  Future<Either<Failure, void>> clearCache() async {
    clearCalls++;
    return result;
  }
}

Track _cachedTrack(
  String id,
  String path, {
  bool isPinned = false,
  TrackSource source = TrackSource.youtube,
}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    artist: 'Artist',
    album: 'Album',
    durationMs: 200000,
    source: source,
    isCached: true,
    isPinned: isPinned,
    localAudioPath: path,
    fileSizeBytes: 400,
  );
}

Future<File> _writeFile(Directory dir, String name) async {
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(List<int>.filled(400, 1));
  return file;
}

void main() {
  group('SettingsController.clearCache', () {
    late _FakeCacheMaintenance maintenance;
    late ProviderContainer container;
    late SettingsController controller;
    var downloadedBuilds = 0;

    setUp(() {
      maintenance = _FakeCacheMaintenance();
      downloadedBuilds = 0;
      container = ProviderContainer(overrides: [
        cacheMaintenanceProvider.overrideWithValue(maintenance),
        settingsRepositoryProvider.overrideWithValue(
          _MockSettingsRepository(),
        ),
        // Mirrors the real downloaded provider, which watches the
        // shared cache revision to recompute after each cache write.
        downloadedTracksProvider.overrideWith((ref) {
          ref.watch(cacheRevisionProvider);
          downloadedBuilds++;
          return const <Track>[];
        }),
      ]);
      addTearDown(container.dispose);
      controller = container.read(settingsControllerProvider);
    });

    test('success bumps cache revision and refreshes downloaded tracks',
        () async {
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 1);
      expect(container.read(cacheRevisionProvider), 0);

      final result = await controller.clearCache();

      expect(maintenance.clearCalls, 1);
      expect(result, isA<Right<Failure, void>>());
      expect(container.read(cacheRevisionProvider), 1);
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 2);
    });

    test('failure returns same failure and does not refresh', () async {
      const failure = CacheFailure('database closed');
      maintenance.clearResult = const Left(failure);
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 1);

      final result = await controller.clearCache();

      expect(maintenance.clearCalls, 1);
      expect(result.fold((f) => f, (_) => null), same(failure));
      expect(container.read(cacheRevisionProvider), 0);
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 1);
    });

    test('cancellation propagates unchanged and does not refresh', () async {
      final cancel = DioException(
        requestOptions: RequestOptions(path: '/cache'),
        type: DioExceptionType.cancel,
      );
      maintenance.error = cancel;
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 1);

      await expectLater(controller.clearCache(), throwsA(same(cancel)));
      expect(container.read(cacheRevisionProvider), 0);
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 1);
    });
  });

  group('composition-root wiring with the real CacheManager', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('voidz_clear_cache_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('binds one manager and preserves pinned and local files', () async {
      final repo = FakeTrackRepository();
      final unpinned = await _writeFile(tempDir, 'unpinned.opus');
      final pinned = await _writeFile(tempDir, 'pinned.opus');
      final local = await _writeFile(tempDir, 'local.opus');
      repo.tracks['unpinned'] = _cachedTrack('unpinned', unpinned.path);
      repo.tracks['pinned'] =
          _cachedTrack('pinned', pinned.path, isPinned: true);
      repo.tracks['local'] =
          _cachedTrack('local', local.path, source: TrackSource.local);

      var downloadedBuilds = 0;
      final container = ProviderContainer(overrides: [
        trackRepositoryProvider.overrideWithValue(repo),
        appSettingsProvider.overrideWith(
          (ref) => Stream.value(const AppSettings()),
        ),
        settingsRepositoryProvider.overrideWithValue(
          _MockSettingsRepository(),
        ),
        downloadedTracksProvider.overrideWith((ref) async {
          ref.watch(cacheRevisionProvider);
          downloadedBuilds++;
          return const <Track>[];
        }),
        cacheMaintenanceOverride,
      ]);
      addTearDown(container.dispose);

      expect(
        container.read(cacheMaintenanceProvider),
        same(container.read(cacheManagerProvider)),
      );
      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 1);

      final controller = container.read(settingsControllerProvider);
      final result = await controller.clearCache();

      expect(result, isA<Right<Failure, void>>());
      expect(await unpinned.exists(), isFalse);
      expect(repo.tracks['unpinned']?.isCached, isFalse);
      expect(await pinned.exists(), isTrue);
      expect(repo.tracks['pinned']?.isCached, isTrue);
      expect(await local.exists(), isTrue);
      expect(container.read(cacheRevisionProvider), 1);

      await container.read(downloadedTracksProvider.future);
      expect(downloadedBuilds, 2);
    });
  });

  group('SettingsScreen clear-cache feedback', () {
    Future<_ResultSettingsController> pumpWith(
      WidgetTester tester,
      Either<Failure, void> result,
    ) async {
      final controller = _ResultSettingsController(result);
      await pumpApp(
        tester,
        const SettingsScreen(),
        overrides: [
          appSettingsProvider.overrideWith(
            (ref) => Stream.value(const AppSettings()),
          ),
          cacheStatsProvider.overrideWith(
            (ref) async => const CacheStats(
              totalCachedTracks: 2,
              totalCacheSizeBytes: 100 * 1024 * 1024,
              maxCacheSizeBytes: 1024 * 1024 * 1024,
              usagePercentage: 0.1,
              pinnedTrackIds: [],
            ),
          ),
          settingsControllerProvider.overrideWithValue(controller),
        ],
      );
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> openClearDialog(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.text('Clear cache'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear cache'));
      await tester.pumpAndSettle();
      expect(find.text('Clear cache?'), findsOneWidget);
    }

    testWidgets('confirmed success shows the cleared snackbar', (tester) async {
      final controller = await pumpWith(tester, const Right(null));
      await openClearDialog(tester);

      await tester.tap(find.text('CLEAR'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(controller.clearCalls, 1);
      expect(find.text('Cache cleared'), findsOneWidget);
      expect(find.textContaining('clear cache. Try again'), findsNothing);
    });

    testWidgets('confirmed failure shows failure copy, not success',
        (tester) async {
      final controller = await pumpWith(
        tester,
        const Left(CacheFailure('database closed')),
      );
      await openClearDialog(tester);

      await tester.tap(find.text('CLEAR'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(controller.clearCalls, 1);
      expect(find.text('Cache cleared'), findsNothing);
      expect(find.textContaining('clear cache. Try again'), findsOneWidget);
    });

    testWidgets('cancelling the dialog never calls clear', (tester) async {
      final controller = await pumpWith(tester, const Right(null));
      await openClearDialog(tester);

      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();

      expect(controller.clearCalls, 0);
      expect(find.text('Cache cleared'), findsNothing);
    });
  });
}
