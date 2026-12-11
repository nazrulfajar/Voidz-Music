import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/theme/app_glass.dart';
import 'package:my_music_player/core/theme/app_sizes.dart';
import 'package:my_music_player/core/theme/app_theme.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart'
    show cacheManagerProvider;
import 'package:my_music_player/features/cache/domain/usecases/cache_manager.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/presentation/providers/downloaded_provider.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_detail_provider.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_provider.dart';
import 'package:my_music_player/features/library/presentation/screens/device_songs_screen.dart';
import 'package:my_music_player/features/library/presentation/screens/downloaded_screen.dart';
import 'package:my_music_player/features/library/presentation/screens/playlist_detail_screen.dart';
import 'package:my_music_player/features/library/presentation/screens/playlists_screen.dart';
import 'package:my_music_player/features/library/presentation/screens/recently_played_screen.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/providers/device_songs_provider.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:my_music_player/main.dart'
    show cacheMaintenanceOverride, playbackSeamOverrides;
import 'package:my_music_player/shared/widgets/app_back_button.dart';
import 'package:my_music_player/shared/widgets/app_list_tile.dart';
import 'package:my_music_player/shared/widgets/glass_surface.dart';
import 'package:my_music_player/shared/widgets/shimmer_loading.dart';

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

class _MockCacheManager extends Mock implements CacheManager {}

Track _track(String id, {bool cached = false}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    artist: 'Artist $id',
    album: 'Album $id',
    durationMs: 200000,
    source: TrackSource.local,
    localAudioPath: 'C:/music/$id.mp3',
    fileSizeBytes: 2 * 1024 * 1024,
    isCached: cached,
  );
}

Playlist _playlist(int id) {
  return Playlist(
    id: id,
    name: 'Focus Flow',
    trackCount: 2,
    createdAt: DateTime(2026, 11, 3),
    updatedAt: DateTime(2026, 11, 3),
  );
}

void main() {
  late FakeAudioPlayerService audio;
  late FakePlaylistRepository repo;

  setUp(() {
    audio = FakeAudioPlayerService();
    repo = FakePlaylistRepository();
  });

  tearDown(() async {
    await audio.disposeFake();
  });

  List<Override> baseOverrides({
    List<Track> device = const [],
    List<Track> downloaded = const [],
    Future<List<Track>>? pendingDownloaded,
    List<Playlist> playlists = const [],
    List<Track> playlistTracks = const [],
    CacheManager? cacheManager,
    Stream<AppSettings>? appSettingsStream,
    void Function()? onDownloadedBuild,
  }) {
    return [
      audioPlayerServiceProvider.overrideWithValue(audio),
      apiServiceProvider.overrideWithValue(FakeApiService()),
      trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
      cacheDownloadServiceProvider.overrideWithValue(
        FakeCacheDownloadService(),
      ),
      queueRepositoryProvider.overrideWithValue(FakeQueueRepository()),
      ...playbackSeamOverrides,
      cacheMaintenanceOverride,
      playlistRepositoryProvider.overrideWithValue(repo),
      appSettingsProvider.overrideWith(
        (ref) => appSettingsStream ?? Stream.value(const AppSettings()),
      ),
      deviceSongsProvider.overrideWith((ref) async => device),
      downloadedTracksProvider.overrideWith((ref) {
        onDownloadedBuild?.call();
        return pendingDownloaded ?? Future.value(downloaded);
      }),
      allPlaylistsProvider.overrideWith((ref) async => playlists),
      playlistTracksProvider.overrideWith(
        (ref, playlist) async => playlistTracks,
      ),
      if (cacheManager != null)
        cacheManagerProvider.overrideWithValue(cacheManager),
    ];
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    required List<Override> overrides,
    double textScale = 1.0,
    bool disableAnimations = false,
    bool settle = true,
    Size surfaceSize = kTestSurfaceSize,
  }) async {
    final container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);

    Widget child = screen;
    if (disableAnimations) {
      child = Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: screen,
        ),
      );
    }

    await pumpApp(
      tester,
      UncontrolledProviderScope(container: container, child: child),
      textScale: textScale,
      surfaceSize: surfaceSize,
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  void expectTransparentScaffold(WidgetTester tester) {
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
      Colors.transparent,
    );
  }

  testWidgets('device songs uses a blurred search field and frosted rows',
      (tester) async {
    await pumpScreen(
      tester,
      const DeviceSongsScreen(),
      overrides: baseOverrides(device: [_track('a'), _track('b')]),
    );

    expectTransparentScaffold(tester);

    final field = find.byKey(const Key('device-songs-search-glass'));
    expect(field, findsOneWidget);
    expect(tester.widget<GlassSurface>(field).quality, GlassQuality.blurred);
    expect(
      find.descendant(of: field, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    final row = find.byKey(const ValueKey('device-song-glass-a'));
    expect(row, findsOneWidget);
    expect(tester.widget<GlassSurface>(row).quality, GlassQuality.frosted);
    expect(
      find.descendant(of: row, matching: find.byType(BackdropFilter)),
      findsNothing,
    );

    final chips = find.byType(ChoiceChip);
    expect(chips, findsNWidgets(3));
    final selected = tester.widget<ChoiceChip>(chips.first);
    expect(selected.selected, isTrue);
    expect(selected.selectedColor, AppGlass.dark.chipSelectedFill);
    final subtle = tester.widget<ChoiceChip>(chips.at(1));
    expect(subtle.selected, isFalse);
    expect(subtle.backgroundColor, AppGlass.dark.chipSubtleFill);

    // Cap: one blurred layer on the screen.
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('downloaded storage summary is the only blur layer',
      (tester) async {
    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(downloaded: [_track('a', cached: true)]),
    );

    expectTransparentScaffold(tester);

    final storage = find.byKey(const Key('downloaded-storage-glass'));
    expect(storage, findsOneWidget);
    expect(tester.widget<GlassSurface>(storage).quality, GlassQuality.blurred);
    expect(
      find.descendant(of: storage, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    final row = find.byKey(const ValueKey('downloaded-row-glass-a'));
    expect(row, findsOneWidget);
    expect(tester.widget<GlassSurface>(row).quality, GlassQuality.frosted);
    expect(
      find.descendant(of: row, matching: find.byType(AppTrackTile)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('downloaded quota follows the live app-settings snapshot',
      (tester) async {
    final settings = StreamController<AppSettings>();
    addTearDown(settings.close);

    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(
        downloaded: [_track('a', cached: true)],
        appSettingsStream: settings.stream,
      ),
      settle: false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // No settings value yet: the canonical AppSettings default quota.
    expect(find.text('2.0 MB / 1 GB'), findsOneWidget);

    settings.add(const AppSettings(maxCacheSizeBytes: 100 * 1024 * 1024));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2.0 MB / 100.0 MB'), findsOneWidget);

    settings.add(const AppSettings(maxCacheSizeBytes: 50 * 1024 * 1024));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2.0 MB / 50.0 MB'), findsOneWidget);
  });

  testWidgets('downloaded app bar is transparent with a unified back button',
      (tester) async {
    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(downloaded: [_track('a', cached: true)]),
    );

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.backgroundColor, Colors.transparent);
    expect(appBar.surfaceTintColor, Colors.transparent);

    final back = tester.widget<AppBackButton>(find.byType(AppBackButton));
    expect(back.fallbackLocation, '/library');
    expect(back.variant, AppBackVariant.plain);
  });

  testWidgets('downloaded back falls back to library on a deep link',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/downloaded',
      routes: [
        GoRoute(
          path: '/downloaded',
          builder: (_, __) => const DownloadedScreen(),
        ),
        GoRoute(
          path: '/library',
          builder: (_, __) => const Scaffold(
            body: Center(child: Text('library-route')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: baseOverrides(downloaded: [_track('a', cached: true)]),
    );
    addTearDown(container.dispose);

    await pumpApp(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(find.text('library-route'), findsOneWidget);
  });

  testWidgets('downloaded loading uses the shared track shimmer',
      (tester) async {
    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(
        pendingDownloaded: Completer<List<Track>>().future,
      ),
      settle: false,
    );

    expect(find.byType(ShimmerTrackTile), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('downloaded row keeps play and remove callbacks', (tester) async {
    final track = _track('a', cached: true);
    final cache = _MockCacheManager();
    when(() => cache.maxCacheSizeBytes).thenReturn(100 * 1024 * 1024);
    when(() => cache.removeCachedTrack(track))
        .thenAnswer((_) async => const Right(true));

    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(
        downloaded: [track],
        cacheManager: cache,
      ),
    );

    final row = find.byKey(const ValueKey('downloaded-row-glass-a'));
    final tile = tester.widget<AppTrackTile>(
      find.descendant(of: row, matching: find.byType(AppTrackTile)),
    );
    expect(tile.onTap, isNotNull);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pump();

    verify(() => cache.removeCachedTrack(track)).called(1);
    verifyNever(() => cache.removeTrackFromCache(track));
  });

  testWidgets('downloaded removal refreshes only after typed success',
      (tester) async {
    final track = _track('a', cached: true);
    final cache = _MockCacheManager();
    when(() => cache.maxCacheSizeBytes).thenReturn(100 * 1024 * 1024);
    when(() => cache.removeCachedTrack(track))
        .thenAnswer((_) async => const Right(true));
    var builds = 0;

    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(
        downloaded: [track],
        cacheManager: cache,
        onDownloadedBuild: () => builds++,
      ),
    );
    expect(builds, 1);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    verify(() => cache.removeCachedTrack(track)).called(1);
    verifyNever(() => cache.removeTrackFromCache(track));
    expect(builds, greaterThan(1));
    expect(find.textContaining('update your library'), findsNothing);
  });

  testWidgets('downloaded removal failure keeps the row and shows error',
      (tester) async {
    final track = _track('a', cached: true);
    final cache = _MockCacheManager();
    when(() => cache.maxCacheSizeBytes).thenReturn(100 * 1024 * 1024);
    when(() => cache.removeCachedTrack(track)).thenAnswer(
      (_) async => const Left(CacheFailure('database unavailable')),
    );
    var builds = 0;

    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(
        downloaded: [track],
        cacheManager: cache,
        onDownloadedBuild: () => builds++,
      ),
    );
    expect(builds, 1);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    verify(() => cache.removeCachedTrack(track)).called(1);
    expect(builds, 1);
    expect(find.textContaining('update your library'), findsOneWidget);
  });

  testWidgets('downloaded removal not-removed result does not refresh',
      (tester) async {
    final track = _track('a', cached: true);
    final cache = _MockCacheManager();
    when(() => cache.maxCacheSizeBytes).thenReturn(100 * 1024 * 1024);
    when(() => cache.removeCachedTrack(track))
        .thenAnswer((_) async => const Right(false));
    var builds = 0;

    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(
        downloaded: [track],
        cacheManager: cache,
        onDownloadedBuild: () => builds++,
      ),
    );
    expect(builds, 1);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    verify(() => cache.removeCachedTrack(track)).called(1);
    expect(builds, 1);
    expect(find.textContaining('update your library'), findsNothing);
  });

  testWidgets('playlists cards are frosted and never blur', (tester) async {
    await pumpScreen(
      tester,
      const PlaylistsScreen(),
      overrides: baseOverrides(playlists: [_playlist(1)]),
    );

    expectTransparentScaffold(tester);

    final newRow = find.byKey(const Key('playlists-new-glass'));
    expect(newRow, findsOneWidget);
    expect(tester.widget<GlassSurface>(newRow).quality, GlassQuality.frosted);

    final card = find.byKey(const ValueKey('playlists-card-glass-1'));
    expect(card, findsOneWidget);
    expect(tester.widget<GlassSurface>(card).quality, GlassQuality.frosted);

    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('playlist detail keeps the scrolling surface frosted',
      (tester) async {
    await pumpScreen(
      tester,
      PlaylistDetailScreen(playlist: _playlist(7)),
      overrides: baseOverrides(
        playlistTracks: [_track('a'), _track('b')],
      ),
    );

    expectTransparentScaffold(tester);

    final summary = find.byKey(const Key('playlist-summary'));
    expect(summary, findsOneWidget);
    expect(tester.widget<GlassSurface>(summary).quality, GlassQuality.frosted);

    final rowMaterial = find.byKey(const ValueKey('playlist-track-a'));
    expect(rowMaterial, findsOneWidget);
    final rowGlass = find.ancestor(
      of: rowMaterial,
      matching: find.byType(GlassSurface),
    );
    expect(rowGlass, findsOneWidget);
    expect(tester.widget<GlassSurface>(rowGlass).quality, GlassQuality.frosted);

    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('recently played summary blurs and rows stay frosted',
      (tester) async {
    repo
      ..recentTracks = [_track('a'), _track('b')]
      ..recentCount = 2;

    await pumpScreen(
      tester,
      const RecentlyPlayedScreen(),
      overrides: baseOverrides(),
    );

    expectTransparentScaffold(tester);

    final summary = find.byKey(const Key('recently-played-summary-glass'));
    expect(summary, findsOneWidget);
    expect(tester.widget<GlassSurface>(summary).quality, GlassQuality.blurred);
    expect(
      find.descendant(of: summary, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    final row = find.byKey(const ValueKey('recently-played-row-glass-a'));
    expect(row, findsOneWidget);
    expect(tester.widget<GlassSurface>(row).quality, GlassQuality.frosted);
    expect(
      find.descendant(of: row, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('recently played rows use the shared 72dp track row height',
      (tester) async {
    repo
      ..recentTracks = [_track('a'), _track('b')]
      ..recentCount = 2;

    await pumpScreen(
      tester,
      const RecentlyPlayedScreen(),
      overrides: baseOverrides(),
    );

    final first = find.byKey(
      const ValueKey('recently-played-row-glass-a'),
    );
    final second = find.byKey(
      const ValueKey('recently-played-row-glass-b'),
    );
    expect(first, findsOneWidget);
    expect(second, findsOneWidget);
    expect(tester.getSize(first).height, AppSizes.trackRowHeight);
    expect(tester.getSize(second).height, AppSizes.trackRowHeight);
  });

  testWidgets('disableAnimations removes the device songs blur',
      (tester) async {
    await pumpScreen(
      tester,
      const DeviceSongsScreen(),
      overrides: baseOverrides(device: [_track('a')]),
      disableAnimations: true,
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.byKey(const Key('device-songs-search-glass')),
      findsOneWidget,
    );
  });

  testWidgets('disableAnimations removes the downloaded blur', (tester) async {
    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(downloaded: [_track('a', cached: true)]),
      disableAnimations: true,
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const Key('downloaded-storage-glass')), findsOneWidget);
  });

  testWidgets('disableAnimations removes the recently played blur',
      (tester) async {
    repo
      ..recentTracks = [_track('a')]
      ..recentCount = 1;
    await pumpScreen(
      tester,
      const RecentlyPlayedScreen(),
      overrides: baseOverrides(),
      disableAnimations: true,
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.byKey(const Key('recently-played-summary-glass')),
      findsOneWidget,
    );
  });

  testWidgets('device songs survives 200% text scale', (tester) async {
    await pumpScreen(
      tester,
      const DeviceSongsScreen(),
      overrides: baseOverrides(device: [_track('a')]),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('downloaded survives 200% text scale', (tester) async {
    await pumpScreen(
      tester,
      const DownloadedScreen(),
      overrides: baseOverrides(downloaded: [_track('a', cached: true)]),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlists survives 200% text scale', (tester) async {
    await pumpScreen(
      tester,
      const PlaylistsScreen(),
      overrides: baseOverrides(playlists: [_playlist(1)]),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlist detail survives 200% text scale', (tester) async {
    await pumpScreen(
      tester,
      PlaylistDetailScreen(playlist: _playlist(7)),
      overrides: baseOverrides(playlistTracks: [_track('a')]),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('recently played survives 200% text scale', (tester) async {
    repo
      ..recentTracks = [_track('a'), _track('b')]
      ..recentCount = 2;
    await pumpScreen(
      tester,
      const RecentlyPlayedScreen(),
      overrides: baseOverrides(),
      textScale: 2.0,
      // Tall surface so both rows are laid out below the 200% summary card.
      surfaceSize: const Size(360, 1600),
    );
    expect(tester.takeException(), isNull);

    final first = tester.getSize(
      find.byKey(const ValueKey('recently-played-row-glass-a')),
    );
    final second = tester.getSize(
      find.byKey(const ValueKey('recently-played-row-glass-b')),
    );
    expect(first.height, greaterThan(AppSizes.trackRowHeight));
    expect(second.height, first.height);
  });
}
