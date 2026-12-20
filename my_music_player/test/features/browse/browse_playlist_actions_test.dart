import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/browse/domain/entities/browse_models.dart';
import 'package:my_music_player/features/browse/presentation/providers/browse_provider.dart';
import 'package:my_music_player/features/browse/presentation/screens/album_screen.dart';
import 'package:my_music_player/features/browse/presentation/screens/playlist_screen.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/library/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_provider.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/providers/add_to_playlist_provider.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

class _StubPlayerController extends PlayerController {
  _StubPlayerController(Ref ref)
      : super(
          FakeAudioPlayerService(),
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        );

  Track? played;
  List<Track>? playedQueue;

  @override
  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    played = track;
    playedQueue = queue;
  }
}

class _RecordingPlaylistRepository extends FakePlaylistRepository {
  List<Track>? addedTracks;
  int? targetPlaylistId;

  @override
  Future<Either<Failure, ({int added, int existed})>> addTracksToPlaylist(
    int playlistId,
    List<Track> tracks,
  ) async {
    targetPlaylistId = playlistId;
    addedTracks = List.of(tracks);
    return Right((added: tracks.length, existed: 0));
  }
}

const _trackA = Track(
  sourceId: 'a',
  title: 'Song A',
  artist: 'Artist',
  durationMs: 1000,
  source: TrackSource.youtube,
);

const _trackB = Track(
  sourceId: 'b',
  title: 'Song B',
  artist: 'Artist',
  durationMs: 2000,
  source: TrackSource.youtube,
);

final _now = DateTime(2026, 12, 20);
final _target = Playlist(
  id: 7,
  name: 'Target',
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  late _RecordingPlaylistRepository repository;
  late _StubPlayerController player;

  setUp(() {
    repository = _RecordingPlaylistRepository();
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    List<Override> extra = const [],
  }) async {
    await pumpApp(
      tester,
      screen,
      overrides: [
        playerControllerProvider.overrideWith(
          (ref) => player = _StubPlayerController(ref),
        ),
        ...playbackSeamOverrides,
        addToPlaylistLauncherProvider.overrideWithValue(showAddToPlaylistSheet),
        allPlaylistsProvider.overrideWith((ref) async => [_target]),
        playlistRepositoryProvider.overrideWithValue(repository),
        ...extra,
      ],
      surfaceSize: const Size(800, 900),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSheetAndPickTarget(WidgetTester tester, int count) async {
    await tester.tap(find.byIcon(Icons.playlist_add));
    await tester.pumpAndSettle();
    expect(find.text('Add to Playlist'), findsOneWidget);
    expect(find.textContaining('only the $count loaded songs'), findsOneWidget);
    await tester.tap(find.text('Target'));
    await tester.pumpAndSettle();
  }

  testWidgets('album Play starts the original queue without opening the picker',
      (tester) async {
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith(
          (ref, id) async => const AlbumDetails(
            browseId: 'a1',
            title: 'Album',
            tracks: [_trackA, _trackB, _trackB],
          ),
        ),
      ],
    );

    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();

    expect(player.played, _trackA);
    expect(player.playedQueue, [_trackA, _trackB, _trackB]);
    expect(find.text('Add to Playlist'), findsNothing);
  });

  testWidgets('album bulk action forwards every loaded track in order',
      (tester) async {
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith(
          (ref, id) async => const AlbumDetails(
            browseId: 'a1',
            title: 'Album',
            tracks: [_trackA, _trackB, _trackB],
          ),
        ),
      ],
    );

    await openSheetAndPickTarget(tester, 3);

    expect(repository.targetPlaylistId, 7);
    expect(
      repository.addedTracks?.map((track) => track.sourceId).toList(),
      ['a', 'b', 'b'],
    );
  });

  testWidgets('playlist bulk action forwards every loaded track in order',
      (tester) async {
    await pumpScreen(
      tester,
      const PlaylistScreen(playlistId: 'p1'),
      extra: [
        playlistDetailsProvider.overrideWith(
          (ref, id) async => const PlaylistDetails(
            browseId: 'p1',
            title: 'Playlist',
            tracks: [_trackA, _trackB],
          ),
        ),
      ],
    );

    await openSheetAndPickTarget(tester, 2);

    expect(repository.targetPlaylistId, 7);
    expect(
      repository.addedTracks?.map((track) => track.sourceId).toList(),
      ['a', 'b'],
    );
  });

  testWidgets('empty album does not open the playlist sheet', (tester) async {
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith(
          (ref, id) async => const AlbumDetails(
            browseId: 'a1',
            title: 'Album',
          ),
        ),
      ],
    );

    await tester.tap(find.byIcon(Icons.playlist_add));
    await tester.pumpAndSettle();

    expect(find.text('Add to Playlist'), findsNothing);
    expect(repository.addedTracks, isNull);
  });

  testWidgets('empty playlist does not open the playlist sheet',
      (tester) async {
    await pumpScreen(
      tester,
      const PlaylistScreen(playlistId: 'p1'),
      extra: [
        playlistDetailsProvider.overrideWith(
          (ref, id) async => const PlaylistDetails(
            browseId: 'p1',
            title: 'Playlist',
          ),
        ),
      ],
    );

    await tester.tap(find.byIcon(Icons.playlist_add));
    await tester.pumpAndSettle();

    expect(find.text('Add to Playlist'), findsNothing);
    expect(repository.addedTracks, isNull);
  });
}
