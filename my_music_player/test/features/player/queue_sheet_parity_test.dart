import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/player/di/player_providers.dart'
    show queueRepositoryProvider, audioPlayerServiceProvider;
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart'
    show PlayerController, playerControllerProvider;
import 'package:my_music_player/shared/playback/player_state.dart';
import 'package:my_music_player/features/player/presentation/widgets/queue_view.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/shared/widgets/app_empty_state.dart';
import 'package:my_music_player/shared/widgets/app_list_tile.dart';
import 'package:my_music_player/shared/widgets/app_track_options_menu.dart';
import 'package:my_music_player/shared/providers/add_to_playlist_provider.dart';

import '../../helpers/pump_app.dart';
import 'presentation/providers/fakes.dart';

Track _track(String id, {int durationMs = 180000}) {
  return Track(
    sourceId: id,
    title: 'Track $id',
    artist: 'Artist $id',
    durationMs: durationMs,
    source: TrackSource.youtube,
  );
}

/// Real controller shape with in-memory queue mutation so the widget test can
/// assert Clear/swipe effects without Isar or a platform player.
class _TestPlayerController extends PlayerController {
  _TestPlayerController(
    super.audioService,
    super.apiService,
    super.trackRepo,
    super.cacheDownloadService,
    super.ref,
    PlayerState seed,
  ) {
    state = seed;
  }

  final List<String> launchedTrackIds = [];
  final List<int> removedIndices = [];
  final List<(int, int)> reorders = [];
  final List<int> skippedIndices = [];
  int dismissCalls = 0;

  /// Replaces the visible player state, as a controller transition would.
  void seed(PlayerState next) => state = next;

  @override
  Future<void> skipToQueueItem(int index) async {
    skippedIndices.add(index);
  }

  @override
  Future<void> removeFromQueue(int index) async {
    removedIndices.add(index);
    final queue = List<Track>.of(state.currentQueue);
    if (index < 0 || index >= queue.length) return;
    final wasCurrent = index == state.currentIndex;
    queue.removeAt(index);
    var newIndex = state.currentIndex;
    if (queue.isEmpty) {
      newIndex = -1;
    } else if (wasCurrent) {
      newIndex = index.clamp(0, queue.length - 1);
    } else if (index < state.currentIndex) {
      newIndex = state.currentIndex - 1;
    }
    state = PlayerState(
      currentTrack: newIndex < 0 ? null : queue[newIndex],
      currentQueue: queue,
      currentIndex: newIndex,
    );
  }

  @override
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    reorders.add((oldIndex, newIndex));
  }

  @override
  Future<void> dismissPlayer() async {
    dismissCalls++;
  }
}

Future<_TestPlayerController> _pumpQueue(
  WidgetTester tester, {
  List<Track>? tracks,
  int currentIndex = 0,
  ThemeMode themeMode = ThemeMode.dark,
  double textScale = 1.0,
  bool shuffle = false,
  LoopMode loopMode = LoopMode.off,
}) async {
  final audio = FakeAudioPlayerService();
  final trackRepo = FakeTrackRepository();
  final queueRepo = FakeQueueRepository();
  final api = FakeApiService();
  final playlistRepo = FakePlaylistRepository();
  final cacheService = FakeCacheDownloadService();
  addTearDown(audio.disposeFake);

  final queue = tracks ?? [_track('a'), _track('b')];
  late _TestPlayerController controller;

  await pumpApp(
    tester,
    ProviderScope(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(api),
        trackRepositoryProvider.overrideWithValue(trackRepo),
        cacheDownloadServiceProvider.overrideWithValue(cacheService),
        queueRepositoryProvider.overrideWithValue(queueRepo),
        playlistRepositoryProvider.overrideWithValue(playlistRepo),
        appSettingsProvider.overrideWith((ref) => const Stream.empty()),
        addToPlaylistLauncherProvider.overrideWithValue((
          context, {
          track,
          tracks,
        }) {
          if (track != null) controller.launchedTrackIds.add(track.sourceId);
        }),
        playerControllerProvider.overrideWith((ref) {
          controller = _TestPlayerController(
            audio,
            api,
            trackRepo,
            cacheService,
            ref,
            PlayerState(
              currentTrack: queue.isEmpty ? null : queue[currentIndex],
              currentQueue: queue,
              currentIndex: queue.isEmpty ? -1 : currentIndex,
              isShuffleEnabled: shuffle,
              loopMode: loopMode,
            ),
          );
          return controller;
        }),
      ],
      child: const Scaffold(body: QueueView()),
    ),
    themeMode: themeMode,
    textScale: textScale,
  );

  return controller;
}

void main() {
  testWidgets('queue header shows count and summed duration', (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c')],
    );

    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('3 songs · 9 min'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(find.textContaining('Queue ('), findsNothing);
  });

  testWidgets('queue duration uses hours when the queue is long',
      (tester) async {
    await _pumpQueue(
      tester,
      tracks: [
        _track('a', durationMs: 46 * 60 * 1000),
        _track('b', durationMs: 46 * 60 * 1000),
      ],
    );

    expect(find.text('2 songs · 1 hr 32 min'), findsOneWidget);
  });

  testWidgets('clear removes only items after the current track',
      (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [
        _track('a'),
        _track('b'),
        _track('c'),
        _track('d'),
        _track('e'),
      ],
      currentIndex: 2,
    );

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear queue?'), findsOneWidget);

    await tester.tap(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    await tester.pumpAndSettle();

    expect(controller.removedIndices, [4, 3]);
    expect(
      controller.state.currentQueue.map((track) => track.title).toList(),
      ['Track a', 'Track b', 'Track c'],
    );
    expect(controller.state.currentTrack?.title, 'Track c');
    expect(controller.dismissCalls, 0);
  });

  testWidgets(
      'sections render current in NOW PLAYING and only later in UP NEXT',
      (tester) async {
    await _pumpQueue(
      tester,
      tracks: [
        _track('a'),
        _track('b'),
        _track('c'),
        _track('d'),
        _track('e'),
      ],
      currentIndex: 2,
    );

    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('UP NEXT'), findsOneWidget);
    expect(find.text('2 songs'), findsOneWidget);
    expect(find.text('Track c'), findsOneWidget);
    expect(find.text('Track d'), findsOneWidget);
    expect(find.text('Track e'), findsOneWidget);
    expect(find.text('Track a').hitTestable(), findsNothing);
    expect(find.text('Track b').hitTestable(), findsNothing);
    expect(find.text('Drag to reorder · Swipe to remove'), findsOneWidget);
  });

  testWidgets('now playing and up next use the shared 48dp artwork',
      (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b')],
    );

    final nowPlaying = tester.getSize(
      find.byKey(const Key('queue-now-playing-artwork')),
    );
    expect(nowPlaying, const Size(48, 48));

    final upNext = tester.getSize(
      find.byKey(const Key('queue-up-next-artwork-1')),
    );
    expect(upNext, const Size(48, 48));
    expect(find.byType(AppTrackTile), findsNWidgets(2));

    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('tapping up next skips to the backing queue index', (
    tester,
  ) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b')],
    );

    await tester.tap(find.text('Track b'));
    await tester.pump();

    expect(controller.skippedIndices, [1]);
  });

  testWidgets('swipe on up next removes the backing queue index',
      (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c'), _track('d')],
      currentIndex: 1,
    );

    await tester.drag(find.text('Track c'), const Offset(-400, 0));
    await tester.pumpAndSettle();

    // Swipe asks first, aligned with the clear-queue confirmation.
    expect(find.text('Clear queue?'), findsOneWidget);
    expect(controller.removedIndices, isEmpty);

    await tester.tap(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    await tester.pumpAndSettle();

    expect(controller.removedIndices, [2]);
  });

  testWidgets('reorder maps the up next section back to queue indices',
      (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c'), _track('d')],
      currentIndex: 1,
    );

    final list = tester.widget<SliverReorderableList>(
      find.byType(SliverReorderableList),
    );
    list.onReorderItem!(0, 1);

    expect(controller.reorders, [(2, 3)]);
  });

  testWidgets('track options use the shared menu and remove the backing index',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final controller = await _pumpQueue(
        tester,
        tracks: [_track('a'), _track('b')],
        currentIndex: 0,
      );

      expect(find.byType(AppTrackOptionsMenu), findsNWidgets(2));
      expect(find.bySemanticsLabel('Track options'), findsNWidgets(2));

      // The second menu belongs to the first up-next row (queue index 1).
      await tester.tap(find.bySemanticsLabel('Track options').at(1));
      await tester.pumpAndSettle();

      expect(find.text('Like'), findsOneWidget);
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(find.text('Remove from queue'), findsOneWidget);

      // The bound launcher actually receives the up-next row's track.
      await tester.tap(find.text('Add to playlist'));
      await tester.pumpAndSettle();
      expect(controller.launchedTrackIds, ['b']);

      await tester.tap(find.bySemanticsLabel('Track options').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from queue'));
      await tester.pumpAndSettle();

      expect(controller.removedIndices, [1]);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('only the reorderable up next row exposes a real drag handle',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpQueue(
        tester,
        tracks: [_track('a'), _track('b')],
        currentIndex: 0,
      );

      expect(find.bySemanticsLabel('Drag to reorder'), findsOneWidget);
      final handle = find.bySemanticsLabel('Drag to reorder');
      expect(
        find.ancestor(
          of: handle,
          matching: find.byType(ReorderableDragStartListener),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('queue-now-playing')),
          matching: find.byIcon(Icons.drag_handle),
        ),
        findsNothing,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('queue handles text scale 2.0 without overflow', (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c')],
      currentIndex: 1,
      textScale: 2.0,
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('NOW PLAYING'), findsOneWidget);
  });

  testWidgets('empty queue uses the shared empty state panel', (tester) async {
    await _pumpQueue(tester, tracks: []);

    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text('Queue is empty'), findsOneWidget);
  });

  testWidgets('previous entries sit above now playing in play order',
      (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c'), _track('d')],
      currentIndex: 2,
    );

    expect(find.byKey(const Key('queue-now-playing')), findsOneWidget);
    expect(find.text('Track b').hitTestable(), findsNothing);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('queue-previously-played-label')),
      findsOneWidget,
    );
    expect(find.text('Track a').hitTestable(), findsOneWidget);
    expect(find.text('Track b').hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Track a')).dy,
      lessThan(tester.getTopLeft(find.text('Track b')).dy),
      reason: 'history reads oldest to newest towards the current track',
    );
  });

  testWidgets('tapping a previous entry jumps to its backing queue index',
      (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c')],
      currentIndex: 2,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track a'));
    await tester.pump();

    expect(controller.skippedIndices, [0]);

    // Playback continues at B: A becomes history and B is current.
    controller.seed(
      PlayerState(
        currentTrack: controller.state.currentQueue[1],
        currentQueue: controller.state.currentQueue,
        currentIndex: 1,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Track b'), findsOneWidget);
  });

  testWidgets('last track keeps earlier entries as history and hides up next',
      (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c')],
      currentIndex: 2,
    );

    expect(find.text('UP NEXT'), findsNothing);
    final clear = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Clear'),
    );
    expect(clear.onPressed, isNull);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(find.text('Track a').hitTestable(), findsOneWidget);
    expect(find.text('Track b').hitTestable(), findsOneWidget);
  });

  testWidgets('removing a previous entry keeps the current track playing',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final controller = await _pumpQueue(
        tester,
        tracks: [_track('a'), _track('b'), _track('c'), _track('d')],
        currentIndex: 2,
      );

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('queue-previously-played-1')),
          matching: find.bySemanticsLabel('Track options'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from queue'));
      await tester.pumpAndSettle();

      expect(controller.removedIndices, [1]);
      expect(controller.state.currentTrack?.title, 'Track c');
      expect(controller.state.currentIndex, 1);
      expect(find.text('Track b'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('shuffled play order drives history and tap indices',
      (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('c'), _track('a'), _track('d'), _track('b')],
      currentIndex: 2,
      shuffle: true,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(find.text('Track c').hitTestable(), findsOneWidget);
    expect(find.text('Track a').hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Track c')).dy,
      lessThan(tester.getTopLeft(find.text('Track a')).dy),
    );

    await tester.tap(find.text('Track a'));
    await tester.pump();

    expect(controller.skippedIndices, [1]);
  });

  testWidgets('repeat mode keeps a single current row', (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b')],
      currentIndex: 1,
      loopMode: LoopMode.one,
    );

    expect(find.text('Track b'), findsOneWidget);
    expect(find.text('Track a').hitTestable(), findsNothing);
    expect(find.text('UP NEXT'), findsNothing);
  });

  testWidgets('a new active queue resets the previous section', (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c')],
      currentIndex: 2,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('Track a').hitTestable(), findsOneWidget);

    controller.seed(
      PlayerState(
        currentTrack: _track('x'),
        currentQueue: [_track('x'), _track('y')],
        currentIndex: 0,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Track a'), findsNothing);
    expect(find.text('Track b'), findsNothing);
    expect(find.text('Track x'), findsOneWidget);
    expect(find.text('Track y'), findsOneWidget);
  });

  testWidgets('duplicate tracks keep distinct history rows', (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('a')],
      currentIndex: 2,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('queue-previously-played-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('queue-previously-played-1')),
      findsOneWidget,
    );
    expect(find.text('Track a'), findsNWidgets(2));

    await tester.tap(find.text('Track a').first);
    await tester.pump();

    expect(controller.skippedIndices, [0]);
  });

  testWidgets('clear upcoming keeps history entries', (tester) async {
    final controller = await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c'), _track('d')],
      currentIndex: 2,
    );

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    await tester.pumpAndSettle();

    expect(
      controller.state.currentQueue.map((track) => track.sourceId),
      ['a', 'b', 'c'],
    );
    expect(controller.state.currentIndex, 2);
    expect(controller.state.currentTrack?.sourceId, 'c');

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('previous rows stay overflow-free at text scale 2.0',
      (tester) async {
    await _pumpQueue(
      tester,
      tracks: [_track('a'), _track('b'), _track('c')],
      currentIndex: 2,
      textScale: 2.0,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Track b').hitTestable(), findsOneWidget);
  });
}
