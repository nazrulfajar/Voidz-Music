import 'package:flutter/material.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/browse_dtos.dart';
import 'package:my_music_player/core/network/track_search_result.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/search/di/search_providers.dart';
import 'package:my_music_player/features/search/domain/entities/search_history_entry.dart';
import 'package:my_music_player/features/search/domain/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';
import 'package:my_music_player/features/search/presentation/screens/search_screen.dart';

import '../../helpers/pump_app.dart';

class _MockSearchHistoryRepository extends Mock
    implements SearchHistoryRepository {}

class _StubSearchApi extends Fake implements ApiService {
  @override
  Future<List<TrackSearchResult>> search(
    String query, {
    String source = 'youtube',
    int limit = 20,
  }) async {
    return const <TrackSearchResult>[];
  }

  @override
  Future<List<SearchBrowseResult>> searchArtistsOrAlbums(
    String query,
    String filter, {
    String source = 'youtube',
    int limit = 20,
  }) async {
    return const <SearchBrowseResult>[];
  }
}

Future<({ProviderContainer container, _MockSearchHistoryRepository history})>
    _pumpSearch(WidgetTester tester) async {
  final history = _MockSearchHistoryRepository();
  when(() => history.add(any())).thenAnswer((_) async => const Right(null));
  when(() => history.delete(any())).thenAnswer((_) async => const Right(null));
  when(() => history.clear()).thenAnswer((_) async => const Right(null));
  when(() => history.watch())
      .thenAnswer((_) => Stream.value(const Right(<SearchHistoryEntry>[])));

  final container = ProviderContainer(
    overrides: [
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      apiServiceProvider.overrideWithValue(_StubSearchApi()),
      searchHistoryRepositoryProvider.overrideWith((ref) => history),
    ],
  );
  addTearDown(container.dispose);

  await pumpApp(
    tester,
    UncontrolledProviderScope(
      container: container,
      child: const SearchScreen(),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, history: history);
}

void main() {
  testWidgets('submitting a search records history exactly once',
      (tester) async {
    final harness = await _pumpSearch(tester);

    await tester.enterText(find.byType(TextField), 'daft punk');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    // Switching filter re-runs the results provider for the same query; the
    // history entry must stay a single one, written by the submit action.
    harness.container.read(searchFilterProvider.notifier).state = 'songs';
    await tester.pumpAndSettle();

    verify(() => harness.history.add('daft punk')).called(1);
  });

  testWidgets('the results provider never writes history by itself',
      (tester) async {
    final harness = await _pumpSearch(tester);

    harness.container.read(searchQueryProvider.notifier).state = 'programmatic';
    await tester.pumpAndSettle();

    verifyNever(() => harness.history.add('programmatic'));
  });
}
