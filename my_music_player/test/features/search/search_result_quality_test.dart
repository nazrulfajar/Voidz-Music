import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';
import 'package:my_music_player/core/network/track_search_result.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/features/search/di/search_providers.dart';
import 'package:my_music_player/features/search/domain/entities/search_history_entry.dart';
import 'package:my_music_player/features/search/domain/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';
import 'package:my_music_player/features/search/presentation/screens/search_screen.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

class _MockSearchHistoryRepository extends Mock
    implements SearchHistoryRepository {}

const _trackWithoutDuration = Track(
  sourceId: 'yt-unknown-duration',
  title: 'Unknown Length',
  artist: 'Some Artist',
  durationMs: 0,
  source: TrackSource.youtube,
);

const _longTrack = Track(
  sourceId: 'yt-long',
  title: 'Long Song',
  artist: 'Long Artist',
  durationMs: 3723000,
  source: TrackSource.youtube,
);

const _songResult = SearchSongResult(
  TrackSearchResult(
    sourceId: 'yt-one-more-time',
    title: 'One More Time',
    artist: 'Daft Punk',
    durationMs: 200000,
  ),
);

const _albumResult = SearchAlbumResult(
  AlbumSummaryDto(
    browseId: 'album-discovery',
    title: 'Discovery',
    artist: 'Daft Punk',
    year: '2001',
  ),
);

const _artistResult = SearchArtistResult(
  ArtistSummaryDto(
    browseId: 'artist-daft-punk',
    name: 'Daft Punk',
    subscribers: '10M subscribers',
  ),
);

const _playlistResult = SearchPlaylistResult(
  PlaylistSummaryDto(
    browseId: 'playlist-chill-mix',
    title: 'Chill Mix',
    author: 'Voidz Radio',
  ),
);

Future<ProviderContainer> _pumpSearch(
  WidgetTester tester, {
  required List<dynamic> results,
  String query = 'daft punk',
  String filter = 'top',
  double textScale = 1.0,
}) async {
  final historyController = _MockSearchHistoryRepository();
  when(() => historyController.delete(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.clear())
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.watch())
      .thenAnswer((_) => Stream.value(const Right(<SearchHistoryEntry>[])));

  final container = ProviderContainer(
    overrides: [
      ...playbackSeamOverrides,
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      searchQueryProvider.overrideWith((ref) => query),
      searchFilterProvider.overrideWith((ref) => filter),
      searchResultsProvider.overrideWith((ref) async => <Object>[...results]),
      searchHistoryRepositoryProvider.overrideWith(
        (ref) => historyController,
      ),
      appSettingsProvider.overrideWith(
        (ref) => Stream.value(const AppSettings()),
      ),
      audioPlayerServiceProvider.overrideWithValue(FakeAudioPlayerService()),
      apiServiceProvider.overrideWithValue(FakeApiService()),
      trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
      cacheDownloadServiceProvider.overrideWithValue(
        FakeCacheDownloadService(),
      ),
    ],
  );
  addTearDown(container.dispose);

  await pumpApp(
    tester,
    UncontrolledProviderScope(
      container: container,
      child: const SearchScreen(),
    ),
    textScale: textScale,
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('unknown duration renders a dash instead of 0:00',
      (tester) async {
    await _pumpSearch(
      tester,
      filter: 'songs',
      results: [_trackWithoutDuration],
    );

    expect(find.text('—'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
  });

  testWidgets('valid durations render m:ss and h:mm:ss', (tester) async {
    await _pumpSearch(
      tester,
      filter: 'songs',
      results: [_trackWithoutDuration, _longTrack],
    );

    expect(find.text('1:02:03'), findsOneWidget);
    expect(find.text('62:03'), findsNothing);
  });

  testWidgets('top results report result count and readable type labels',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(
        tester,
        results: [_songResult, _albumResult, _artistResult],
      );

      expect(find.text('3 results'), findsOneWidget);
      expect(find.text('3 tracks'), findsNothing);
      expect(find.text('Album • Daft Punk • 2001'), findsOneWidget);
      expect(find.text('Artist • 10M subscribers'), findsOneWidget);

      final album = find.bySemanticsLabel(
        'Album, Discovery, by Daft Punk',
      );
      final artist = find.bySemanticsLabel('Artist, Daft Punk');
      final track = find.bySemanticsLabel(
        'Track, One More Time, by Daft Punk',
      );

      expect(album, findsOneWidget);
      expect(artist, findsOneWidget);
      expect(track, findsOneWidget);

      for (final row in [album, artist, track]) {
        expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('songs filter reports song count', (tester) async {
    await _pumpSearch(
      tester,
      filter: 'songs',
      results: [_trackWithoutDuration, _longTrack],
    );

    expect(find.text('2 songs'), findsOneWidget);
    expect(find.text('2 tracks'), findsNothing);
  });

  testWidgets('playlist results keep author, zero count, and semantics',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(tester, results: [_playlistResult]);

      expect(find.text('Playlist • Voidz Radio • 0'), findsOneWidget);

      final playlist = find.bySemanticsLabel(
        'Playlist, Chill Mix, by Voidz Radio',
      );
      expect(playlist, findsOneWidget);
      expect(tester.getSize(playlist).height, greaterThanOrEqualTo(48));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('mixed top results survive text scale 2.0 without overflow',
      (tester) async {
    await _pumpSearch(
      tester,
      results: [_songResult, _albumResult, _artistResult],
      textScale: 2.0,
    );

    expect(find.text('One More Time'), findsOneWidget);
    expect(find.text('Discovery'), findsOneWidget);
    expect(find.text('Daft Punk'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
