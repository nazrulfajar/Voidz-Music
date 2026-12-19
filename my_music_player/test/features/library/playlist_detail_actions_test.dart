import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/library/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_detail_provider.dart';
import 'package:my_music_player/features/library/presentation/screens/playlist_detail_screen.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

final _now = DateTime(2026, 12, 20);

Track _track(String id) {
  return Track(
    sourceId: id,
    title: 'Song $id',
    artist: 'Artist',
    durationMs: 180000,
    source: TrackSource.youtube,
  );
}

Playlist _systemPlaylist({int trackCount = 3}) {
  return Playlist(
    id: -1,
    name: 'Liked Songs',
    isSystem: true,
    trackCount: trackCount,
    createdAt: _now,
    updatedAt: _now,
  );
}

Playlist _userPlaylist({int id = 7, String name = 'Road Trip'}) {
  return Playlist(
    id: id,
    name: name,
    createdAt: _now,
    updatedAt: _now,
  );
}

/// In-memory repository that records the bulk write the picker performs.
class _RecordingPlaylistRepository extends FakePlaylistRepository {
  _RecordingPlaylistRepository({this.playlists = const []});

  final List<Playlist> playlists;
  int? lastPlaylistId;
  List<Track>? lastTracks;

  @override
  Future<Either<Failure, Playlist>> getVirtualPlaylist(
    String virtualId,
  ) async {
    return Right(
      Playlist(
        id: -1,
        name: virtualId,
        isSystem: true,
        createdAt: _now,
        updatedAt: _now,
      ),
    );
  }

  @override
  Future<Either<Failure, List<Playlist>>> getAllPlaylists() async {
    return Right(playlists);
  }

  @override
  Future<Either<Failure, ({int added, int existed})>> addTracksToPlaylist(
    int playlistId,
    List<Track> tracks,
  ) async {
    lastPlaylistId = playlistId;
    lastTracks = List<Track>.of(tracks);
    return Right((added: tracks.length, existed: 0));
  }
}

class _StubPlayerController extends PlayerController {
  _StubPlayerController(Ref ref)
      : super(
          FakeAudioPlayerService(),
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        );
}

Future<_RecordingPlaylistRepository> _pumpDetail(
  WidgetTester tester, {
  required Playlist playlist,
  required List<Track> tracks,
  _RecordingPlaylistRepository? repository,
}) async {
  final repo = repository ?? _RecordingPlaylistRepository();
  await pumpApp(
    tester,
    PlaylistDetailScreen(playlist: playlist),
    overrides: [
      collectionPlaylistBinding,
      playlistRepositoryProvider.overrideWithValue(repo),
      playlistTracksProvider.overrideWith((ref, arg) async => tracks),
      playerControllerProvider
          .overrideWith((ref) => _StubPlayerController(ref)),
    ],
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('system playlist copies every track to a playlist',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final tracks = [
      _track('a'),
      _track('b'),
      _track('b'),
      _track('c'),
    ];
    final repository = _RecordingPlaylistRepository(
      playlists: [_userPlaylist()],
    );
    await _pumpDetail(
      tester,
      playlist: _systemPlaylist(),
      tracks: tracks,
      repository: repository,
    );

    expect(find.bySemanticsLabel('Add to playlist'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.playlist_add));
    await tester.pumpAndSettle();
    expect(find.text('Road Trip'), findsOneWidget);

    await tester.tap(find.text('Road Trip'));
    await tester.pumpAndSettle();

    expect(repository.lastPlaylistId, 7);
    expect(
      repository.lastTracks?.map((track) => track.sourceId).toList(),
      ['a', 'b', 'b', 'c'],
    );
    semantics.dispose();
  });

  testWidgets('system playlist keeps the read-only indicator', (tester) async {
    await _pumpDetail(
      tester,
      playlist: _systemPlaylist(),
      tracks: [_track('a')],
    );

    expect(find.byIcon(Icons.playlist_add), findsOneWidget);

    final more = find.descendant(
      of: find.byKey(const Key('playlist-actions-more')),
      matching: find.byIcon(Icons.more_horiz),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Read-only auto-playlist'), findsOneWidget);
    expect(find.text('Delete playlist'), findsNothing);
  });

  testWidgets('user playlist has no collection copy action', (tester) async {
    await _pumpDetail(
      tester,
      playlist: _userPlaylist(),
      tracks: [_track('a')],
    );

    expect(find.byIcon(Icons.playlist_add), findsNothing);
  });

  testWidgets('empty system playlist has no collection copy action',
      (tester) async {
    await _pumpDetail(
      tester,
      playlist: _systemPlaylist(trackCount: 0),
      tracks: const [],
    );

    expect(find.byIcon(Icons.playlist_add), findsNothing);
  });
}
