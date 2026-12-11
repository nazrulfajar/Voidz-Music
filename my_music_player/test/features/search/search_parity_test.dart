import 'package:flutter/material.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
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

const _track = Track(
  sourceId: 'yt-one-more-time',
  title: 'One More Time',
  artist: 'Daft Punk',
  durationMs: 200000,
  source: TrackSource.youtube,
);

// Fresh VISIONOS URL so the actual controller's resolver short-circuits
// in the tap test below instead of calling the fake API service.
final _playableTrack = Track(
  sourceId: 'yt-playable',
  title: 'One More Time',
  artist: 'Daft Punk',
  durationMs: 200000,
  source: TrackSource.youtube,
  streamUrl: 'https://example.invalid/stream?c=VISIONOS',
  streamUrlExpiresAt: DateTime(2099, 1, 1),
);

SearchHistoryEntry _history(int id, String query) {
  return SearchHistoryEntry(
      id: id, query: query, timestamp: DateTime(2026, 11, 2));
}

late ProviderContainer _container;
late _MockSearchHistoryRepository _historyController;

Future<void> _pumpSearch(
  WidgetTester tester, {
  List<dynamic> results = const [],
  String query = '',
  String filter = 'top',
  List<SearchHistoryEntry> history = const [],
  ThemeMode themeMode = ThemeMode.dark,
  double textScale = 1.0,
  Size surfaceSize = kTestSurfaceSize,
}) async {
  _historyController = _MockSearchHistoryRepository();
  when(() => _historyController.delete(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => _historyController.clear())
      .thenAnswer((_) async => const Right(null));
  when(() => _historyController.watch())
      .thenAnswer((_) => Stream.value(Right(history)));

  _container = ProviderContainer(
    overrides: [
      ...playbackSeamOverrides,
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      searchQueryProvider.overrideWith((ref) => query),
      searchFilterProvider.overrideWith((ref) => filter),
      searchResultsProvider.overrideWith((ref) async => <Object>[...results]),
      searchHistoryRepositoryProvider.overrideWith(
        (ref) => _historyController,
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
      queueRepositoryProvider.overrideWithValue(FakeQueueRepository()),
    ],
  );
  addTearDown(_container.dispose);

  await pumpApp(
    tester,
    UncontrolledProviderScope(
      container: _container,
      child: const SearchScreen(),
    ),
    themeMode: themeMode,
    textScale: textScale,
    surfaceSize: surfaceSize,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('track count and duration use the secondary text token',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track],
    );

    final count = tester.widget<Text>(find.text('1 song'));
    expect(count.style?.color, AppColors.dark.textSecondary);
    expect(count.style?.color, isNot(AppColors.dark.textMuted));

    final duration = tester.widget<Text>(find.text('3:20'));
    expect(duration.style?.color, AppColors.dark.textSecondary);
    expect(duration.style?.color, isNot(AppColors.dark.textMuted));
  });

  testWidgets('light theme also uses secondary for count and duration',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track],
      themeMode: ThemeMode.light,
    );

    expect(
      tester.widget<Text>(find.text('1 song')).style?.color,
      AppColors.light.textSecondary,
    );
    expect(
      tester.widget<Text>(find.text('3:20')).style?.color,
      AppColors.light.textSecondary,
    );
  });

  testWidgets('filter chips expose a label and a 48dp tap target',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(tester, surfaceSize: const Size(800, 640));

      const filters = <String, String>{
        'All': 'top',
        'Songs': 'songs',
        'Artists': 'artists',
        'Albums': 'albums',
        'Playlists': 'playlists',
      };

      for (final entry in filters.entries) {
        final chip = find.bySemanticsLabel('Filter ${entry.key}');
        await tester.scrollUntilVisible(
          chip,
          80,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(chip, findsOneWidget, reason: '${entry.key} semantics');

        final node = tester.getSemantics(chip);
        expect(
          node.getSemanticsData().flagsCollection.isButton,
          isTrue,
          reason: '${entry.key} is a button',
        );

        final target = tester.getSize(chip);
        expect(
          target.height,
          greaterThanOrEqualTo(48),
          reason: '${entry.key} height',
        );
        expect(
          target.width,
          greaterThanOrEqualTo(48),
          reason: '${entry.key} width',
        );

        final visual = tester.getSize(
          find.byKey(ValueKey('search-filter-chip-${entry.value}')),
        );
        expect(visual.height, 48, reason: '${entry.key} visual height');
      }

      await tester.tap(find.bySemanticsLabel('Filter Playlists'));
      await tester.pump();
      expect(_container.read(searchFilterProvider), 'playlists');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('tapping a recent search fills the query field', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
      );

      expect(find.text('RECENT SEARCHES'), findsOneWidget);

      final remove = find.bySemanticsLabel('Remove daft punk');
      expect(remove, findsOneWidget);
      final removeSize = tester.getSize(remove);
      expect(removeSize.width, greaterThanOrEqualTo(48));
      expect(removeSize.height, greaterThanOrEqualTo(48));

      await tester.tap(remove);
      await tester.pump();
      verify(() => _historyController.delete(1)).called(1);

      await tester.tap(find.text('daft punk'));
      await tester.pumpAndSettle();

      expect(_container.read(searchQueryProvider), 'daft punk');
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, 'daft punk');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('the recent searches header can clear history', (tester) async {
    await _pumpSearch(
      tester,
      history: [_history(1, 'daft punk'), _history(2, 'justice')],
    );

    await tester.tap(find.text('Clear'));
    await tester.pump();

    verify(() => _historyController.clear()).called(1);
  });

  testWidgets('search field is 47dp with a labeled 48dp clear action',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(tester);

      expect(tester.getSize(find.byType(TextField)).height, 47);

      final searchIcon = tester.widget<Icon>(
        find.byIcon(Icons.search_rounded).first,
      );
      expect(searchIcon.size, 18);

      await tester.enterText(find.byType(TextField), 'daft punk');
      await tester.pump();

      final clear = find.bySemanticsLabel('Clear search');
      expect(clear, findsOneWidget);
      final clearSize = tester.getSize(clear);
      expect(clearSize.width, greaterThanOrEqualTo(48));
      expect(clearSize.height, greaterThanOrEqualTo(48));

      await tester.tap(clear);
      await tester.pumpAndSettle();

      expect(_container.read(searchQueryProvider), '');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '',
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('result rows show title, artist, duration and no legacy sources',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track],
    );

    expect(find.text('SONGS'), findsOneWidget);
    expect(find.text('One More Time'), findsOneWidget);
    expect(find.text('Daft Punk'), findsOneWidget);
    expect(find.text('3:20'), findsOneWidget);
    expect(find.textContaining('SoundCloud'), findsNothing);
    expect(find.textContaining('Jamendo'), findsNothing);
  });

  testWidgets('tapping a track row plays it as the only queued track',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_playableTrack],
    );

    await tester.ensureVisible(find.text('One More Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One More Time'));
    // playTrack awaits the permission plugin channel, which never
    // completes under FakeAsync; flush it in the real-async zone.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    final state = _container.read(playerControllerProvider);
    expect(state.currentTrack?.sourceId, 'yt-playable');
    expect(
      state.currentQueue.map((track) => track.sourceId),
      ['yt-playable'],
    );
  });

  testWidgets('results survive text scale 2.0 without overflow',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track],
      textScale: 2.0,
    );

    expect(find.text('One More Time'), findsOneWidget);
    expect(find.text('3:20'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent searches survive text scale 2.0 without overflow',
      (tester) async {
    await _pumpSearch(
      tester,
      history: [
        _history(1, 'the weeknd blinding lights'),
        _history(2, 'daft punk'),
      ],
      textScale: 2.0,
    );

    expect(find.text('RECENT SEARCHES'), findsOneWidget);
    expect(find.text('the weeknd blinding lights'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
