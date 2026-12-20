// Regression coverage for recent searches (#26): recent search chips must size
// themselves from the query text, wrap only when a row is full, and keep the
// 48 dp tap targets for the query and its remove action.
import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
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

typedef _RecentHarness = ({
  ProviderContainer container,
  _MockSearchHistoryRepository repository,
  StreamController<List<SearchHistoryEntry>> history,
});

SearchHistoryEntry _history(int id, String query) {
  return SearchHistoryEntry(
      id: id, query: query, timestamp: DateTime(2026, 12, 20));
}

Finder _chip(int id) => find.byKey(ValueKey('search-recent-glass-$id'));

Finder _wrapAround(Finder chip) =>
    find.ancestor(of: chip, matching: find.byType(Wrap));

/// Pumps the real [SearchScreen] with a controllable recent-search stream.
Future<_RecentHarness> _pumpRecent(
  WidgetTester tester, {
  List<String> queries = const ['a', 'bb', 'ccc'],
  Size surfaceSize = const Size(390, 844),
  double textScale = 1.0,
}) async {
  final repository = _MockSearchHistoryRepository();
  when(() => repository.add(any())).thenAnswer((_) async => const Right(null));
  when(() => repository.delete(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => repository.clear()).thenAnswer((_) async => const Right(null));

  // Broadcast so a re-listen after the idle section is rebuilt cannot throw.
  final history = StreamController<List<SearchHistoryEntry>>.broadcast();
  addTearDown(history.close);

  final container = ProviderContainer(
    overrides: [
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      apiServiceProvider.overrideWithValue(_StubSearchApi()),
      searchHistoryProvider.overrideWith((ref) => history.stream),
      searchHistoryRepositoryProvider.overrideWith((ref) => repository),
    ],
  );
  addTearDown(container.dispose);

  await pumpApp(
    tester,
    UncontrolledProviderScope(
      container: container,
      child: const SearchScreen(),
    ),
    surfaceSize: surfaceSize,
    textScale: textScale,
  );
  history.add([
    for (var index = 0; index < queries.length; index++)
      _history(index + 1, queries[index]),
  ]);
  await tester.pumpAndSettle();

  return (container: container, repository: repository, history: history);
}

void main() {
  for (final width in <double>[390, 600]) {
    testWidgets(
      'three short recent chips share one row at ${width.toInt()} dp',
      (tester) async {
        await _pumpRecent(tester,
            queries: const ['a', 'bb', 'music'], surfaceSize: Size(width, 844));

        final chips = [for (var id = 1; id <= 3; id++) _chip(id)];
        final wrapWidth = tester.getSize(_wrapAround(chips.first)).width;
        final widths = [for (final chip in chips) tester.getSize(chip).width];

        // A short query must not stretch its chip across the whole row.
        for (final chipWidth in widths) {
          expect(chipWidth, lessThan(wrapWidth));
        }
        // Even a one-letter query needs its own 48 dp tap target.
        for (final query in ['a', 'bb', 'music']) {
          final target = find
              .ancestor(of: find.text(query), matching: find.byType(InkWell))
              .first;
          final size = tester.getSize(target);
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
        expect(widths.last, greaterThan(widths.first));

        final tops = [for (final chip in chips) tester.getTopLeft(chip).dy];
        expect(tops.toSet(), hasLength(1),
            reason: 'all three chips stay on the first row');

        final lefts = [for (final chip in chips) tester.getTopLeft(chip).dx];
        expect(lefts[0], lessThan(lefts[1]));
        expect(lefts[1], lessThan(lefts[2]));

        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the last recent chip wraps on a 320 dp screen', (tester) async {
    await _pumpRecent(
      tester,
      queries: const ['daft punk', 'get lucky', 'one more time'],
      surfaceSize: const Size(320, 844),
    );

    final chips = [for (var id = 1; id <= 3; id++) _chip(id)];
    final wrapWidth = tester.getSize(_wrapAround(chips.first)).width;

    for (final chip in chips) {
      expect(tester.getSize(chip).width, lessThanOrEqualTo(wrapWidth));
    }
    expect(
      tester.getTopLeft(chips[2]).dy,
      greaterThan(tester.getTopLeft(chips[0]).dy),
      reason: 'the third chip moves to a new run instead of overflowing',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent chips keep 48 dp targets at 200 percent text',
      (tester) async {
    await _pumpRecent(tester, textScale: 2.0);

    final chips = [for (var id = 1; id <= 3; id++) _chip(id)];
    final wrapWidth = tester.getSize(_wrapAround(chips.first)).width;

    for (final chip in chips) {
      expect(tester.getSize(chip).width, lessThanOrEqualTo(wrapWidth));
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
    }
    expect(
      tester.getSize(find.descendant(
        of: _chip(2),
        matching: find.byType(IconButton),
      )),
      const Size(48, 48),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long recent query stays inside the row and ellipsizes',
      (tester) async {
    const query = 'a very long recent query that keeps going and going';
    await _pumpRecent(tester, queries: const [query]);

    final chip = _chip(1);
    final wrapWidth = tester.getSize(_wrapAround(chip)).width;
    expect(tester.getSize(chip).width, lessThanOrEqualTo(wrapWidth));

    final text = tester.widget<Text>(find.text(query));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(
      tester.getSize(find.descendant(
        of: chip,
        matching: find.byType(IconButton),
      )),
      const Size(48, 48),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent chips reflow after rotating the screen', (tester) async {
    await _pumpRecent(tester);

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();

    final wrapWidth = tester.getSize(_wrapAround(_chip(1))).width;
    expect(wrapWidth, lessThanOrEqualTo(420 - 32),
        reason: 'the content column keeps its 420 dp cap in landscape');
    final tops = [
      for (var id = 1; id <= 3; id++) tester.getTopLeft(_chip(id)).dy,
    ];
    expect(tops.toSet(), hasLength(1));
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a recent chip loads its query', (tester) async {
    final harness = await _pumpRecent(tester);

    await tester.tap(find.text('bb'));
    await tester.pumpAndSettle();

    expect(harness.container.read(searchQueryProvider), 'bb');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'bb',
    );
  });

  testWidgets('removing one recent search deletes only that entry',
      (tester) async {
    final harness = await _pumpRecent(tester);

    await tester.tap(find.byTooltip('Remove bb'));
    await tester.pumpAndSettle();

    verify(() => harness.repository.delete(2)).called(1);
    verifyNever(() => harness.repository.clear());

    harness.history.add([_history(1, 'a'), _history(3, 'ccc')]);
    await tester.pumpAndSettle();

    expect(_chip(1), findsOneWidget);
    expect(_chip(2), findsNothing);
    expect(find.text('bb'), findsNothing);
    expect(_chip(3), findsOneWidget);
  });

  testWidgets('clearing recent searches removes every chip', (tester) async {
    final harness = await _pumpRecent(tester);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    verify(() => harness.repository.clear()).called(1);
    verifyNever(() => harness.repository.delete(any()));

    harness.history.add(const <SearchHistoryEntry>[]);
    await tester.pumpAndSettle();

    expect(find.text('RECENT SEARCHES'), findsNothing);
    expect(_chip(1), findsNothing);
    expect(_chip(2), findsNothing);
    expect(_chip(3), findsNothing);
  });
}
