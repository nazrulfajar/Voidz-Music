import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/core/theme/app_glass.dart';
import 'package:my_music_player/features/browse/domain/entities/browse_models.dart';
import 'package:my_music_player/features/browse/presentation/providers/browse_provider.dart';
import 'package:my_music_player/features/browse/presentation/screens/album_screen.dart';
import 'package:my_music_player/features/browse/presentation/screens/artist_screen.dart';
import 'package:my_music_player/features/browse/presentation/screens/playlist_screen.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/playback/playback_providers.dart';
import 'package:my_music_player/shared/widgets/app_empty_state.dart';
import 'package:my_music_player/shared/providers/add_to_playlist_provider.dart';
import 'package:my_music_player/shared/widgets/glass_surface.dart';
import 'package:my_music_player/shared/widgets/shimmer_loading.dart';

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
}

/// Records play commands issued through the shared playback seam.
class _RecordingPlaybackCommands implements PlaybackCommands {
  Track? playedTrack;
  List<Track>? playedQueue;

  @override
  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    playedTrack = track;
    playedQueue = queue;
  }

  @override
  Future<void> addToQueue(Track track, {bool playNext = false}) async {}

  @override
  Future<void> togglePlayPause() async {}

  @override
  Future<void> seek(Duration position) async {}
}

const _track = Track(
  sourceId: 'v1',
  title: 'Track one',
  artist: 'Artist one',
  durationMs: 1000,
  source: TrackSource.youtube,
);

const _album = AlbumDetails(
  browseId: 'a1',
  title: 'Album one',
  artist: 'Artist one',
  year: '2026',
  trackCount: 1,
  tracks: [_track],
);

const _artist = ArtistDetails(
  browseId: 'r1',
  name: 'Artist one',
  subscribers: '1 subscriber',
  topSongs: [_track],
);

const _playlist = PlaylistDetails(
  browseId: 'p1',
  title: 'Playlist one',
  author: 'Author one',
  trackCount: 1,
  tracks: [_track],
);

void main() {
  List<Override> overrides() => [
        playerControllerProvider.overrideWith(
          (ref) => _StubPlayerController(ref),
        ),
        ...playbackSeamOverrides,
      ];

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    Size surfaceSize = kTestSurfaceSize,
    List<Override> extra = const [],
  }) async {
    await pumpApp(
      tester,
      ProviderScope(
        overrides: [...overrides(), ...extra],
        child: screen,
      ),
      surfaceSize: surfaceSize,
    );
    await tester.pump();
  }

  double heroHeight(WidgetTester tester) {
    return tester
        .widget<SliverAppBar>(find.byType(SliverAppBar))
        .expandedHeight!;
  }

  testWidgets('album detail is transparent glass and keeps one frosted row',
      (tester) async {
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith((ref, id) async => _album),
      ],
    );
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.transparent);
    expect(find.byType(BackdropFilter), findsNothing);

    final row = find.byType(GlassSurface);
    expect(row, findsWidgets);
    expect(
      tester.widget<GlassSurface>(row.first).quality,
      GlassQuality.frosted,
    );

    final artist = tester.widget<Text>(find.text('Artist one').first);
    expect(artist.style?.color, AppColors.dark.textSecondary);
  });

  testWidgets('album hero height follows the viewport', (tester) async {
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith((ref, id) async => _album),
      ],
    );
    await tester.pumpAndSettle();
    expect(heroHeight(tester), 640 * 0.45);

    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      surfaceSize: const Size(640, 360),
      extra: [
        albumDetailsProvider.overrideWith((ref, id) async => _album),
      ],
    );
    await tester.pumpAndSettle();
    expect(heroHeight(tester), 220);
  });

  testWidgets('artist hero is capped at 300 and singles use token text',
      (tester) async {
    await pumpScreen(
      tester,
      const ArtistScreen(artistId: 'r1'),
      surfaceSize: const Size(800, 900),
      extra: [
        artistDetailsProvider.overrideWith((ref, id) async => _artist),
      ],
    );
    await tester.pumpAndSettle();

    expect(heroHeight(tester), 300);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.transparent);
    final subscribers = tester.widget<Text>(find.text('1 subscriber'));
    expect(subscribers.style?.color, AppColors.dark.textSecondary);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('playlist hero is capped at 350 and drops the double padding',
      (tester) async {
    await pumpScreen(
      tester,
      const PlaylistScreen(playlistId: 'p1'),
      surfaceSize: const Size(800, 900),
      extra: [
        playlistDetailsProvider.overrideWith((ref, id) async => _playlist),
      ],
    );
    await tester.pumpAndSettle();

    expect(heroHeight(tester), 350);
    expect(find.text('Author one'), findsOneWidget);
    // The list no longer appends its own 120dp spacer item; the shared
    // ChromeBottomSliver owns the bottom inset.
    final list = tester.widget<SliverList>(find.byType(SliverList));
    final delegate = list.delegate as SliverChildBuilderDelegate;
    expect(delegate.childCount, 1);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('album error shows a localized panel with retry, never the cause',
      (tester) async {
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith(
          (ref, id) async => throw Exception('raw-parse-detail'),
        ),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('Could not load album'), findsOneWidget);
    expect(find.textContaining('raw-parse-detail'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('artist error uses the shared panel', (tester) async {
    await pumpScreen(
      tester,
      const ArtistScreen(artistId: 'r1'),
      extra: [
        artistDetailsProvider.overrideWith(
          (ref, id) async => throw Exception('artist-raw'),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('Could not load artist'), findsOneWidget);
    expect(find.textContaining('artist-raw'), findsNothing);
  });

  testWidgets('playlist error uses the shared panel', (tester) async {
    await pumpScreen(
      tester,
      const PlaylistScreen(playlistId: 'p1'),
      extra: [
        playlistDetailsProvider.overrideWith(
          (ref, id) async => throw Exception('playlist-raw'),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('Could not load playlist'), findsOneWidget);
    expect(find.textContaining('playlist-raw'), findsNothing);
  });

  testWidgets('detail loading uses the shared shimmer, not a bare spinner',
      (tester) async {
    final pending = Completer<AlbumDetails>();
    await pumpScreen(
      tester,
      const AlbumScreen(albumId: 'a1'),
      extra: [
        albumDetailsProvider.overrideWith((ref, id) => pending.future),
      ],
    );

    expect(find.byType(ShimmerSection), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  final detailCases =
      <({String name, Widget screen, String key, Override details})>[
    (
      name: 'album',
      screen: const AlbumScreen(albumId: 'a1'),
      key: 'album-track-options-v1',
      details: albumDetailsProvider.overrideWith((ref, id) async => _album),
    ),
    (
      name: 'artist',
      screen: const ArtistScreen(artistId: 'r1'),
      key: 'artist-track-options-v1',
      details: artistDetailsProvider.overrideWith((ref, id) async => _artist),
    ),
    (
      name: 'playlist',
      screen: const PlaylistScreen(playlistId: 'p1'),
      key: 'playlist-track-options-v1',
      details:
          playlistDetailsProvider.overrideWith((ref, id) async => _playlist),
    ),
  ];

  for (final detailCase in detailCases) {
    testWidgets('${detailCase.name} track options hide without a launcher',
        (tester) async {
      await pumpScreen(tester, detailCase.screen, extra: [detailCase.details]);
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey(detailCase.key)), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(ValueKey(detailCase.key)),
          matching: find.byType(PopupMenuButton),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.more_vert), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('${detailCase.name} track options launch when bound',
        (tester) async {
      final launched = <String?>[];
      await pumpScreen(
        tester,
        detailCase.screen,
        extra: [
          detailCase.details,
          addToPlaylistLauncherProvider.overrideWithValue((
            context, {
            track,
            tracks,
          }) {
            launched.add(track?.sourceId);
          }),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey(detailCase.key)));
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsOneWidget);

      await tester.tap(find.text('Add to playlist'));
      await tester.pumpAndSettle();
      expect(launched, ['v1']);
      expect(tester.takeException(), isNull);
    });
  }

  for (final detailCase in detailCases) {
    testWidgets('${detailCase.name} track tap plays through the playback seam',
        (tester) async {
      final commands = _RecordingPlaybackCommands();
      await pumpApp(
        tester,
        ProviderScope(
          overrides: [
            playerControllerProvider.overrideWith(
              (ref) => _StubPlayerController(ref),
            ),
            playbackStateProvider.overrideWith(
              (ref) => ref.watch(playerControllerProvider),
            ),
            playbackCommandsProvider.overrideWithValue(commands),
            detailCase.details,
          ],
          child: detailCase.screen,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Track one'));
      await tester.pumpAndSettle();

      expect(commands.playedTrack?.sourceId, 'v1');
      expect(commands.playedQueue?.map((track) => track.sourceId), ['v1']);
      expect(tester.takeException(), isNull);
    });
  }
}
