import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/features/library/presentation/providers/device_songs_sections_provider.dart';
import 'package:my_music_player/features/library/presentation/screens/device_songs_screen.dart';
import 'package:my_music_player/features/library/presentation/widgets/device_songs_helpers.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/providers/device_songs_provider.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart'
    show PlayerController, playerControllerProvider;
import 'package:my_music_player/shared/playback/player_state.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/widgets/app_list_tile.dart';

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

Track _track({
  required String id,
  required String title,
  String artist = 'Nadia',
  String? album = 'Night Roads',
  int durationMs = 60000,
  int? trackNumber,
  int? discNumber,
  int? year,
  String? thumb,
}) {
  return Track(
    sourceId: id,
    title: title,
    artist: artist,
    album: album,
    durationMs: durationMs,
    source: TrackSource.local,
    localAudioPath: '/music/$id.mp3',
    isCached: true,
    trackNumber: trackNumber,
    discNumber: discNumber,
    year: year,
    localThumbnailPath: thumb,
  );
}

DeviceSongsSectionsInput _input({
  required List<Track> tracks,
  String query = '',
  DeviceFilter filter = DeviceFilter.songs,
  String? selectedArtist,
  String? selectedAlbumKey,
  String unknownArtistLabel = 'Unknown Artist',
  String unknownAlbumLabel = 'Unknown Album',
}) {
  return DeviceSongsSectionsInput(
    tracks: tracks,
    query: query,
    filter: filter,
    selectedArtist: selectedArtist,
    selectedAlbumKey: selectedAlbumKey,
    unknownArtistLabel: unknownArtistLabel,
    unknownAlbumLabel: unknownAlbumLabel,
  );
}

void main() {
  group('device songs sections (provider)', () {
    late ProviderContainer container;
    final subs = <ProviderSubscription<dynamic>>[];

    DeviceSongsSections read(DeviceSongsSectionsInput input) {
      subs.add(
        container.listen(deviceSongsSectionsProvider(input), (_, __) {}),
      );
      return container.read(deviceSongsSectionsProvider(input));
    }

    setUp(() {
      container = ProviderContainer();
    });

    tearDown(() {
      for (final sub in subs) {
        sub.close();
      }
      subs.clear();
      container.dispose();
    });

    test('songs mode filters by query across title, artist and album', () {
      final tracks = [
        _track(id: '1', title: 'Sunset Drive'),
        _track(id: '2', title: 'Morning Light', album: 'Blue'),
        _track(id: '3', title: 'Ocean', artist: 'Baim'),
      ];

      final all = read(_input(tracks: tracks));
      expect(all.mode, DeviceSongsSectionMode.songs);
      expect(all.songs.map((t) => t.sourceId), ['1', '2', '3']);

      final byTitle = read(_input(tracks: tracks, query: 'sunset'));
      expect(byTitle.songs.map((t) => t.sourceId), ['1']);

      final byAlbum = read(_input(tracks: tracks, query: 'BLUE'));
      expect(byAlbum.songs.map((t) => t.sourceId), ['2']);

      final byArtist = read(_input(tracks: tracks, query: 'baim'));
      expect(byArtist.songs.map((t) => t.sourceId), ['3']);
    });

    test('artists mode groups, labels blanks and sorts by name', () {
      final tracks = [
        _track(id: '1', title: 'A', durationMs: 1000),
        _track(id: '2', title: 'B', durationMs: 2000, thumb: '/thumb.jpg'),
        _track(id: '3', title: 'C', artist: 'baim'),
        _track(id: '4', title: 'D', artist: '  '),
      ];

      final sections =
          read(_input(tracks: tracks, filter: DeviceFilter.artists));
      expect(sections.mode, DeviceSongsSectionMode.artists);
      expect(sections.artistEntries.map((e) => e.key), [
        'baim',
        'Nadia',
        'Unknown Artist',
      ]);
      final nadia = sections.artistEntries.firstWhere((e) => e.key == 'Nadia');
      expect(nadia.tracks.map((t) => t.sourceId), ['1', '2']);
      expect(nadia.totalMs, 3000);
      expect(nadia.thumbnailPath, '/thumb.jpg');

      final filtered = read(
          _input(tracks: tracks, filter: DeviceFilter.artists, query: 'nad'));
      expect(filtered.artistEntries.map((e) => e.key), ['Nadia']);
    });

    test('albums mode groups with unknown labels and sorts by album', () {
      final tracks = [
        _track(id: '1', title: 'A', album: 'Night Roads'),
        _track(id: '2', title: 'B', album: 'blue'),
        _track(id: '3', title: 'C', album: null, artist: ''),
      ];

      final sections =
          read(_input(tracks: tracks, filter: DeviceFilter.albums));
      expect(sections.mode, DeviceSongsSectionMode.albums);
      expect(sections.albumEntries.map((e) => e.key), [
        'blue|||Nadia',
        'Night Roads|||Nadia',
        'Unknown Album|||Unknown Artist',
      ]);

      final byArtist = read(
        _input(tracks: tracks, filter: DeviceFilter.albums, query: 'nadia'),
      );
      expect(byArtist.albumEntries.map((e) => e.key), [
        'blue|||Nadia',
        'Night Roads|||Nadia',
      ]);
    });

    test(
      'artist albums sort by raw-first year, entry tracks by disc/track',
      () {
        final tracks = [
          _track(
            id: '1',
            title: 'Second Cut',
            artist: 'Cici',
            album: 'Shifted',
            trackNumber: 2,
            year: 2001,
          ),
          _track(
            id: '2',
            title: 'First Cut',
            artist: 'Cici',
            album: 'Shifted',
            trackNumber: 1,
            year: 2099,
            thumb: '/first.jpg',
          ),
          _track(
            id: '3',
            title: 'Other Song',
            artist: 'Cici',
            album: 'Other',
            trackNumber: 1,
            year: 2050,
          ),
          _track(
            id: '4',
            title: 'Not Cici',
            artist: 'Dedi',
            album: 'Elsewhere',
            year: 1900,
          ),
        ];

        final sections = read(_input(tracks: tracks, selectedArtist: 'Cici'));
        expect(sections.mode, DeviceSongsSectionMode.artistAlbums);
        expect(sections.artistAlbumEntries.map((e) => e.key), [
          'Shifted|||Cici',
          'Other|||Cici',
        ]);
        final shifted = sections.artistAlbumEntries.first;
        expect(shifted.tracks.map((t) => t.sourceId), ['2', '1']);
        expect(shifted.thumbnailPath, '/first.jpg');
      },
    );

    test('album detail sorts by disc then track number, then filters', () {
      final tracks = [
        _track(
          id: '1',
          title: 'Disc Two Opener',
          album: 'Night Roads',
          discNumber: 2,
          trackNumber: 1,
        ),
        _track(
          id: '2',
          title: 'Disc One Closer',
          album: 'Night Roads',
          discNumber: 1,
          trackNumber: 9,
        ),
        _track(
          id: '3',
          title: 'Disc One Opener',
          album: 'Night Roads',
          discNumber: 1,
          trackNumber: 1,
        ),
      ];

      final sections =
          read(_input(tracks: tracks, selectedAlbumKey: 'Night Roads|||Nadia'));
      expect(sections.mode, DeviceSongsSectionMode.albumDetail);
      expect(sections.albumTracks.map((t) => t.sourceId), ['3', '2', '1']);

      final filtered = read(
        _input(
            tracks: tracks,
            query: 'closer',
            selectedAlbumKey: 'Night Roads|||Nadia'),
      );
      expect(filtered.albumTracks.map((t) => t.sourceId), ['2']);

      final missing =
          read(_input(tracks: tracks, selectedAlbumKey: 'Nope|||Nadia'));
      expect(missing.albumTracks, isEmpty);
    });

    test('unknown labels come from the input locale', () {
      final tracks = [
        _track(id: '1', title: 'A', artist: '', album: null),
      ];

      final sections = read(
        _input(
          tracks: tracks,
          filter: DeviceFilter.artists,
          unknownArtistLabel: 'Artis tidak dikenal',
          unknownAlbumLabel: 'Album tidak dikenal',
        ),
      );
      expect(sections.artistEntries.single.key, 'Artis tidak dikenal');
    });

    test('memoized by input: same input reuses, new tracks recompute', () {
      final tracks = [
        _track(id: '1', title: 'A'),
      ];

      final first = read(_input(tracks: tracks));
      final second = read(_input(tracks: tracks));
      expect(identical(first, second), isTrue);

      // A rescan emits a fresh list from the repository; a new list
      // identity with the same query/selection must recompute.
      final refreshedTracks = [
        _track(id: '1', title: 'A'),
        _track(id: '2', title: 'B'),
      ];
      final afterTracksChange = read(_input(tracks: refreshedTracks));
      expect(identical(first, afterTracksChange), isFalse);
      expect(afterTracksChange.songs.map((t) => t.sourceId), ['1', '2']);

      final afterQueryChange = read(
        _input(tracks: refreshedTracks, query: 'a'),
      );
      expect(identical(afterTracksChange, afterQueryChange), isFalse);
    });
  });

  group('device songs screen rebuild contract', () {
    List<Override> overrides(FakeAudioPlayerService audio) => [
          audioPlayerServiceProvider.overrideWithValue(audio),
          apiServiceProvider.overrideWithValue(FakeApiService()),
          trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
          cacheDownloadServiceProvider.overrideWithValue(
            FakeCacheDownloadService(),
          ),
          queueRepositoryProvider.overrideWithValue(FakeQueueRepository()),
          playlistRepositoryProvider
              .overrideWithValue(FakePlaylistRepository()),
          appSettingsProvider.overrideWith(
            (ref) => const Stream<AppSettings>.empty(),
          ),
          deviceSongsProvider.overrideWith((ref) async => _screenTracks),
          playerControllerProvider.overrideWith(
            (ref) => _TestPlayerController(ref),
          ),
          ...playbackSeamOverrides,
        ];

    testWidgets('playback change does not recompute sections; query does', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: overrides(FakeAudioPlayerService()),
      );
      addTearDown(container.dispose);
      final sub = container.listen(
        deviceSongsSectionsProvider(_input(tracks: _screenTracks)),
        (_, __) {},
      );
      addTearDown(sub.close);

      await pumpApp(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: const DeviceSongsScreen(),
        ),
        locale: const Locale('en'),
      );
      await tester.pumpAndSettle();

      final before = container
          .read(deviceSongsSectionsProvider(_input(tracks: _screenTracks)));
      expect(find.text('Sunset Drive'), findsOneWidget);

      await tester.tap(find.text('Sunset Drive'));
      await tester.pumpAndSettle();

      expect(
        container.read(playerControllerProvider).currentTrack?.sourceId,
        'device-1',
      );
      final afterPlay = container
          .read(deviceSongsSectionsProvider(_input(tracks: _screenTracks)));
      expect(identical(before, afterPlay), isTrue);
      Finder playingIcon(String title) => find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(AppTrackTile),
            ),
            matching: find.byIcon(Icons.equalizer),
          );
      expect(playingIcon('Sunset Drive'), findsWidgets);
      expect(playingIcon('Morning Light'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'morning');
      await tester.pumpAndSettle();
      expect(find.text('Sunset Drive'), findsNothing);
      expect(find.text('Morning Light'), findsWidgets);
      final afterQuery = container.read(
        deviceSongsSectionsProvider(
          _input(tracks: _screenTracks, query: 'morning'),
        ),
      );
      expect(identical(before, afterQuery), isFalse);
    });
  });
}

/// Player controller whose playTrack only records the selection as current
/// state, following the home_screen_test seam for widget tests.
class _TestPlayerController extends PlayerController {
  _TestPlayerController(Ref ref)
      : super(
          FakeAudioPlayerService(),
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        );

  @override
  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    state = PlayerState(
      currentTrack: track,
      currentQueue: queue ?? [track],
      currentIndex: 0,
      isPlaying: true,
      duration: Duration(milliseconds: track.durationMs),
    );
  }
}

const _screenTracks = <Track>[
  Track(
    sourceId: 'device-1',
    title: 'Sunset Drive',
    artist: 'Nadia',
    album: 'Night Roads',
    durationMs: 215000,
    source: TrackSource.local,
    localAudioPath: '/music/sunset.mp3',
    isCached: true,
    fileSizeBytes: 5242880,
    audioFormat: 'mp3',
    bitrateKbps: 320,
    trackNumber: 2,
  ),
  Track(
    sourceId: 'device-2',
    title: 'Morning Light',
    artist: 'Nadia',
    album: 'Night Roads',
    durationMs: 188000,
    source: TrackSource.local,
    localAudioPath: '/music/morning.mp3',
    isCached: true,
    fileSizeBytes: 4194304,
    audioFormat: 'm4a',
    bitrateKbps: 256,
    trackNumber: 1,
  ),
];
