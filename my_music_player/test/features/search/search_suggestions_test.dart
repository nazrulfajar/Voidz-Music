import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';
import 'package:my_music_player/core/network/track_search_result.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/di/cache_providers.dart';
import 'package:my_music_player/features/player/di/player_providers.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/features/search/di/search_providers.dart';
import 'package:my_music_player/features/search/domain/entities/search_history_entry.dart';
import 'package:my_music_player/features/search/domain/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/helpers/search_suggestions.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';
import 'package:my_music_player/features/search/presentation/screens/search_screen.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

class _MockSearchHistoryRepository extends Mock
    implements SearchHistoryRepository {}

/// Records every submitted search so a test can prove typing never fires
/// one, while still answering the results provider.
class _RecordingSearchApi extends Fake implements ApiService {
  final List<String> queries = <String>[];

  @override
  Future<List<TrackSearchResult>> search(
    String query, {
    String source = 'youtube',
    int limit = 20,
  }) async {
    queries.add(query);
    return const <TrackSearchResult>[];
  }

  @override
  Future<List<SearchBrowseResult>> searchArtistsOrAlbums(
    String query,
    String filter, {
    String source = 'youtube',
    int limit = 20,
  }) async {
    queries.add(query);
    return const <SearchBrowseResult>[];
  }
}

class _Harness {
  const _Harness(this.container, this.history, this.api);

  final ProviderContainer container;
  final _MockSearchHistoryRepository history;
  final _RecordingSearchApi api;
}

SearchHistoryEntry _history(int id, String query) {
  return SearchHistoryEntry(
      id: id, query: query, timestamp: DateTime(2026, 12, 20));
}

Future<_Harness> _pumpSearch(
  WidgetTester tester, {
  List<SearchHistoryEntry> history = const <SearchHistoryEntry>[],
  SearchSuggestionSeeds seeds = const SearchSuggestionSeeds(),
  bool online = true,
  bool overrideSeeds = true,
}) async {
  final historyController = _MockSearchHistoryRepository();
  when(() => historyController.add(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.delete(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.clear())
      .thenAnswer((_) async => const Right(null));

  final api = _RecordingSearchApi();
  final container = ProviderContainer(
    overrides: [
      ...playbackSeamOverrides,
      connectivityProvider.overrideWith((ref) => Stream.value(online)),
      apiServiceProvider.overrideWithValue(api),
      searchHistoryProvider.overrideWith((ref) => Stream.value(history)),
      searchHistoryRepositoryProvider.overrideWith((ref) => historyController),
      if (overrideSeeds) searchSuggestionSeedsProvider.overrideWithValue(seeds),
      appSettingsProvider.overrideWith(
        (ref) => Stream.value(const AppSettings()),
      ),
      audioPlayerServiceProvider.overrideWithValue(FakeAudioPlayerService()),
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
    surfaceSize: const Size(800, 640),
  );
  await tester.pumpAndSettle();
  return _Harness(container, historyController, api);
}

void main() {
  group('buildSearchSuggestions', () {
    test('an empty draft suggests nothing', () {
      expect(
        buildSearchSuggestions(query: '   ', history: ['daft punk']),
        isEmpty,
      );
    });

    test('caps at six and dedupes ignoring case', () {
      final suggestions = buildSearchSuggestions(
        query: 'a',
        history: ['Alpha', 'alpha'],
        titles: [
          'ALPHA',
          'Beta',
          'Gamma',
          'Delta',
          'Epsilon',
          'Zeta',
          'Theta',
          'Kappa'
        ],
      );

      expect(suggestions, hasLength(6));
      expect(
        suggestions.where((item) => item.value.toLowerCase() == 'alpha'),
        hasLength(1),
      );
      expect(suggestions.first.value, 'Alpha');
    });

    test('prefix matches rank before matches inside a word', () {
      final suggestions = buildSearchSuggestions(
        query: 'punk',
        history: ['daft punk'],
        artists: ['Punk Radio'],
      );

      expect(
        suggestions.map((item) => item.value),
        ['Punk Radio', 'daft punk'],
      );
    });

    test('keeps history, then titles, then artists on equal matches', () {
      final suggestions = buildSearchSuggestions(
        query: 'da',
        history: ['Dance'],
        titles: ['Daft'],
        artists: ['David'],
      );

      expect(
        suggestions.map((item) => item.value),
        ['Dance', 'Daft', 'David'],
      );
    });

    test('drops the exact draft and blank entries', () {
      final suggestions = buildSearchSuggestions(
        query: 'daft punk',
        history: ['daft punk', '   ', 'daft punk live'],
      );

      expect(suggestions.map((item) => item.value), ['daft punk live']);
    });

    test('keeps the source of every suggestion', () {
      final suggestions = buildSearchSuggestions(
        query: 'd',
        history: ['daft punk'],
        titles: ['Discovery'],
        artists: ['Daft Punk Artist'],
      );

      expect(
        suggestions.map((item) => item.source),
        [
          SearchSuggestionSource.history,
          SearchSuggestionSource.trackTitle,
          SearchSuggestionSource.artist,
        ],
      );
    });
  });

  group('SearchScreen suggestions', () {
    testWidgets(
        'typing shows history, title and artist suggestions '
        'without searching', (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
        seeds: const SearchSuggestionSeeds(
          titles: ['One More Time'],
          artists: ['Daft Punk'],
        ),
      );

      await tester.enterText(find.byType(TextField), 'da');
      await tester.pump();

      // The artist is the same text as the history entry: one row only.
      expect(find.text('daft punk'), findsOneWidget);
      expect(find.text('Daft Punk'), findsNothing);
      expect(find.text('One More Time'), findsNothing);

      await tester.enterText(find.byType(TextField), 'one');
      await tester.pump();

      expect(find.text('One More Time'), findsOneWidget);

      verifyNever(() => harness.history.add(any()));
      expect(harness.api.queries, isEmpty);
    });

    testWidgets('fast typing keeps prefix matches first and stays local',
        (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
        seeds: const SearchSuggestionSeeds(titles: ['Punk Talks']),
      );

      for (final draft in ['p', 'pu', 'pun', 'punk']) {
        await tester.enterText(find.byType(TextField), draft);
        await tester.pump();
      }

      final prefix = tester.getTopLeft(
        find.byKey(const ValueKey('search-suggestion-Punk Talks')),
      );
      final substring = tester.getTopLeft(
        find.byKey(const ValueKey('search-suggestion-daft punk')),
      );
      expect(prefix.dy, lessThan(substring.dy));

      // No search request is pending, so no reversed or stale response can
      // reorder the rows.
      expect(harness.api.queries, isEmpty);
      verifyNever(() => harness.history.add(any()));
    });

    testWidgets(
        'the arrow completes the draft without searching or '
        'recording history', (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
      );

      await tester.enterText(find.byType(TextField), 'da');
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SearchScreen)),
      );
      final arrow = find.byKey(
        const ValueKey('search-suggestion-complete-daft punk'),
      );
      expect(tester.widget<IconButton>(arrow).tooltip,
          l10n.searchCompleteQuery('daft punk'));

      await tester.tap(arrow);
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'daft punk',
      );
      expect(harness.container.read(searchQueryProvider), isEmpty);
      verifyNever(() => harness.history.add(any()));
      expect(harness.api.queries, isEmpty);
    });

    testWidgets('tapping a suggestion searches once and records history once',
        (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
      );

      await tester.enterText(find.byType(TextField), 'da');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('search-suggestion-daft punk')),
      );
      await tester.pumpAndSettle();

      expect(harness.container.read(searchQueryProvider), 'daft punk');
      verify(() => harness.history.add('daft punk')).called(1);
      expect(harness.api.queries, ['daft punk']);
    });

    testWidgets('reselecting the active query dismisses completions',
        (tester) async {
      final harness =
          await _pumpSearch(tester, history: [_history(1, 'daft punk')]);
      for (var i = 0; i < 2; i++) {
        await tester.enterText(find.byType(TextField), 'da');
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey('search-suggestion-daft punk')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('search-suggestions')), findsNothing);
      }
      expect(harness.api.queries, ['daft punk']);
    });

    testWidgets('Enter submits the draft once', (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
      );

      await tester.enterText(find.byType(TextField), 'daft');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(harness.container.read(searchQueryProvider), 'daft');
      verify(() => harness.history.add('daft')).called(1);
    });

    testWidgets('clearing the draft brings recent searches back',
        (tester) async {
      await _pumpSearch(tester, history: [_history(1, 'justice')]);

      await tester.enterText(find.byType(TextField), 'jus');
      await tester.pump();

      expect(
        find.byKey(const ValueKey('search-suggestion-justice')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search-recent-glass-1')),
        findsNothing,
      );

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('search-recent-glass-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search-suggestion-justice')),
        findsNothing,
      );
    });

    testWidgets('IME composing text never submits or records history',
        (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
      );

      await tester.showKeyboard(find.byType(TextField));
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'daf',
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pump();

      expect(harness.container.read(searchQueryProvider), isEmpty);
      verifyNever(() => harness.history.add(any()));
      expect(harness.api.queries, isEmpty);
    });

    testWidgets('offline offers local completions without searching',
        (tester) async {
      final harness = await _pumpSearch(
        tester,
        online: false,
        history: [_history(1, 'daft punk')],
      );

      await tester.enterText(find.byType(TextField), 'da');
      await tester.pumpAndSettle();
      await tester.tap(find.text('daft punk'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'daft punk');
      expect(harness.api.queries, isEmpty);
      verifyNever(() => harness.history.add(any()));
    });

    testWidgets('suggestions never start the playback stack', (tester) async {
      final harness = await _pumpSearch(
        tester,
        history: [_history(1, 'daft punk')],
        overrideSeeds: false,
      );

      await tester.enterText(find.byType(TextField), 'da');
      await tester.pump();

      expect(
        harness.container.read(playerControllerProvider.exists),
        isFalse,
        reason: 'local suggestions must not instantiate the player',
      );
    });
  });
}
