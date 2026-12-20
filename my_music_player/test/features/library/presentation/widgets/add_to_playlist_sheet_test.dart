import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/theme/app_radius.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import '../../../../helpers/pump_app.dart';
import '../../../player/presentation/providers/fakes.dart';

const _track = Track(
  sourceId: 't1',
  title: 'Song',
  artist: 'Artist',
  durationMs: 1000,
  source: TrackSource.local,
);

final _now = DateTime(2026, 12, 10);

Track _trackWithId(String id) => Track(
      sourceId: id,
      title: 'Song $id',
      artist: 'Artist',
      durationMs: 1000,
      source: TrackSource.local,
    );

Playlist _playlist({int? id, required String name, bool isSystem = false}) {
  return Playlist(
    id: id,
    name: name,
    isSystem: isSystem,
    createdAt: _now,
    updatedAt: _now,
  );
}

/// Serves only the system playlists, so the sheet shows its empty state.
class _SheetPlaylistRepository extends FakePlaylistRepository {
  @override
  Future<Either<Failure, Playlist>> getVirtualPlaylist(String virtualId) async {
    return Right(_playlist(name: virtualId, isSystem: true));
  }
}

/// In-memory repository that records the writes the sheet performs.
class _RecordingPlaylistRepository extends FakePlaylistRepository {
  _RecordingPlaylistRepository({this.playlists = const []});

  final List<Playlist> playlists;
  int createCalls = 0;
  int addCalls = 0;
  int? lastPlaylistId;
  List<Track>? lastTracks;
  Either<Failure, ({int added, int existed})>? addResult;
  Completer<Either<Failure, ({int added, int existed})>>? addCompleter;
  Completer<Either<Failure, Playlist>>? createCompleter;

  @override
  Future<Either<Failure, Playlist>> getVirtualPlaylist(
    String virtualId,
  ) async {
    return Right(_playlist(name: virtualId, isSystem: true));
  }

  @override
  Future<Either<Failure, List<Playlist>>> getAllPlaylists() async {
    return Right(playlists);
  }

  @override
  Future<Either<Failure, Playlist>> createPlaylist(
    String name, {
    String? description,
  }) {
    createCalls++;
    final pending = createCompleter;
    if (pending != null) return pending.future;
    return Future.value(
      Right(
        Playlist(id: 42, name: name, createdAt: _now, updatedAt: _now),
      ),
    );
  }

  @override
  Future<Either<Failure, ({int added, int existed})>> addTracksToPlaylist(
    int playlistId,
    List<Track> tracks,
  ) async {
    addCalls++;
    lastPlaylistId = playlistId;
    lastTracks = List.of(tracks);
    final pending = addCompleter;
    if (pending != null) return pending.future;
    return addResult ?? Right((added: tracks.length, existed: 0));
  }
}

class _Host extends StatelessWidget {
  const _Host({this.tracks});

  final List<Track>? tracks;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => tracks == null
              ? showAddToPlaylistSheet(context, track: _track)
              : showAddToPlaylistSheet(context, tracks: tracks),
          child: const Text('open'),
        ),
      ),
    );
  }
}

Future<_RecordingPlaylistRepository> _openSheet(
  WidgetTester tester, {
  _RecordingPlaylistRepository? repository,
  List<Track>? tracks,
}) async {
  final repo = repository ?? _RecordingPlaylistRepository();
  await pumpApp(
    tester,
    _Host(tracks: tracks),
    overrides: [
      playlistRepositoryProvider.overrideWithValue(repo),
    ],
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('keeps the T10 sheet geometry and the empty-state actions',
      (tester) async {
    await pumpApp(
      tester,
      const _Host(),
      overrides: [
        playlistRepositoryProvider.overrideWithValue(
          _SheetPlaylistRepository(),
        ),
      ],
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Add to Playlist'), findsOneWidget);
    // T10: a 32x4 drag handle and a 24dp top radius.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.constraints ==
                const BoxConstraints.tightFor(width: 32, height: 4),
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((widget) {
        if (widget is! Container) return false;
        final decoration = widget.decoration;
        return decoration is BoxDecoration &&
            decoration.borderRadius ==
                const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.xxxl),
                );
      }),
      findsOneWidget,
    );
    expect(find.text('No custom playlists found.'), findsOneWidget);
    expect(find.text('Create New Playlist'), findsOneWidget);
  });

  testWidgets('adds to an existing playlist and reports both counts',
      (tester) async {
    final repo = _RecordingPlaylistRepository(
      playlists: [_playlist(id: 7, name: 'Roadtrip')],
    )..addResult = const Right((added: 2, existed: 1));
    await _openSheet(
      tester,
      repository: repo,
      tracks: [_trackWithId('a'), _trackWithId('b'), _trackWithId('c')],
    );

    expect(find.text('Roadtrip'), findsOneWidget);
    await tester.tap(find.text('Roadtrip'));
    await tester.pumpAndSettle();

    expect(repo.addCalls, 1);
    expect(repo.lastPlaylistId, 7);
    expect(find.textContaining('Added 2 tracks to Roadtrip'), findsOneWidget);
    expect(find.textContaining('1 already existed'), findsOneWidget);
  });

  testWidgets('ignores a second tap while the add is in flight',
      (tester) async {
    final repo = _RecordingPlaylistRepository(
      playlists: [_playlist(id: 7, name: 'Roadtrip')],
    )..addCompleter = Completer<Either<Failure, ({int added, int existed})>>();
    await _openSheet(tester, repository: repo);

    await tester.tap(find.text('Roadtrip'));
    await tester.tap(find.text('Roadtrip'));

    expect(repo.addCalls, 1);

    repo.addCompleter!.complete(const Right((added: 1, existed: 0)));
    await tester.pumpAndSettle();
    expect(repo.addCalls, 1);
  });

  testWidgets('cancel in the create dialog writes nothing', (tester) async {
    final repo = _RecordingPlaylistRepository();
    await _openSheet(tester, repository: repo);

    await tester.tap(find.text('Create New Playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Roadtrip');
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));

    expect(repo.createCalls, 0);
    expect(repo.addCalls, 0);
  });

  testWidgets('creates a playlist and adds the tracks to it', (tester) async {
    final repo = _RecordingPlaylistRepository();
    await _openSheet(
      tester,
      repository: repo,
      tracks: [_trackWithId('a'), _trackWithId('b')],
    );

    await tester.tap(find.text('Create New Playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Roadtrip');
    await tester.tap(find.widgetWithText(TextButton, 'Create & Add'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));

    expect(repo.createCalls, 1);
    expect(repo.addCalls, 1);
    expect(repo.lastPlaylistId, 42);
    expect(repo.lastTracks!.map((track) => track.sourceId), ['a', 'b']);
    expect(find.textContaining('Added 2 tracks to Roadtrip'), findsOneWidget);
  });

  testWidgets('a double tap on Create pops the dialog only once',
      (tester) async {
    final repo = _RecordingPlaylistRepository()
      ..createCompleter = Completer<Either<Failure, Playlist>>();
    await _openSheet(tester, repository: repo);

    await tester.tap(find.text('Create New Playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Roadtrip');
    await tester.tap(find.widgetWithText(TextButton, 'Create & Add'));
    await tester.tap(find.widgetWithText(TextButton, 'Create & Add'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // The second pop must not close the sheet behind the dialog.
    expect(find.text('Add to Playlist'), findsOneWidget);

    repo.createCompleter!.complete(
      Right(
          Playlist(id: 42, name: 'Roadtrip', createdAt: _now, updatedAt: _now)),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.addCalls, 1);
  });

  testWidgets('reports when the track is already in the playlist',
      (tester) async {
    final repo = _RecordingPlaylistRepository(
      playlists: [_playlist(id: 7, name: 'Roadtrip')],
    )..addResult = const Right((added: 0, existed: 1));
    await _openSheet(tester, repository: repo);

    await tester.tap(find.text('Roadtrip'));
    await tester.pumpAndSettle();

    expect(find.text('Already in Roadtrip'), findsOneWidget);
  });

  testWidgets('shows the failure message when the add fails', (tester) async {
    final repo = _RecordingPlaylistRepository(
      playlists: [_playlist(id: 7, name: 'Roadtrip')],
    )..addResult = const Left(CacheFailure('disk full'));
    await _openSheet(tester, repository: repo);

    await tester.tap(find.text('Roadtrip'));
    await tester.pumpAndSettle();

    expect(find.text('disk full'), findsOneWidget);
  });

  testWidgets('does not open for an empty track list', (tester) async {
    await _openSheet(tester, tracks: const []);

    expect(find.text('Add to Playlist'), findsNothing);
  });
}
