import 'package:flutter/material.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/core/theme/app_glass.dart';
import 'package:my_music_player/core/theme/app_sizes.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/features/search/data/models/search_history_model.dart';
import 'package:my_music_player/features/search/data/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';
import 'package:my_music_player/features/search/presentation/screens/search_screen.dart';
import 'package:my_music_player/features/settings/data/models/app_settings_model.dart';
import 'package:my_music_player/features/settings/presentation/providers/settings_provider.dart';
import 'package:my_music_player/shared/widgets/glass_filter_chip.dart';
import 'package:my_music_player/shared/widgets/glass_surface.dart';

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

const _getLucky = Track(
  sourceId: 'yt-get-lucky',
  title: 'Get Lucky',
  artist: 'Daft Punk',
  durationMs: 369000,
  source: TrackSource.youtube,
);

SearchHistoryModel _history(int id, String query) {
  return SearchHistoryModel()
    ..id = id
    ..query = query
    ..timestamp = DateTime(2026, 11, 3);
}

Future<void> _pumpSearch(
  WidgetTester tester, {
  List<dynamic> results = const [],
  String query = '',
  String filter = 'top',
  List<SearchHistoryModel> history = const [],
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  final historyController = _MockSearchHistoryRepository();
  when(() => historyController.delete(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.clear())
      .thenAnswer((_) async => const Right(null));

  final container = ProviderContainer(
    overrides: [
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      searchQueryProvider.overrideWith((ref) => query),
      searchFilterProvider.overrideWith((ref) => filter),
      searchResultsProvider.overrideWith((ref) async => <Object>[...results]),
      searchHistoryProvider.overrideWith((ref) => Stream.value(history)),
      searchHistoryRepositoryProvider.overrideWith(
        (ref) => historyController,
      ),
      appSettingsProvider.overrideWith(
        (ref) => Stream.value(AppSettingsModel()),
      ),
      audioPlayerServiceProvider.overrideWithValue(FakeAudioPlayerService()),
      apiServiceProvider.overrideWithValue(FakeApiService()),
      trackRepositoryProvider.overrideWithValue(FakeTrackRepository()),
      cacheDownloadServiceProvider.overrideWithValue(
        FakeCacheDownloadService(),
      ),
    ],
  );
  addTearDown(container.dispose);

  const screen = SearchScreen();
  Widget child = screen;
  if (disableAnimations) {
    child = Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: screen,
      ),
    );
  }

  await pumpApp(
    tester,
    UncontrolledProviderScope(
      container: container,
      child: child,
    ),
    textScale: textScale,
    surfaceSize: const Size(800, 640),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('search field and browse entry use glass over the aurora',
      (tester) async {
    await _pumpSearch(tester, history: [_history(1, 'daft punk')]);

    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.transparent,
    );

    final fieldFinder = find.byKey(const Key('search-field-glass'));
    final field = tester.widget<GlassSurface>(fieldFinder);
    expect(field.quality, GlassQuality.blurred);
    expect(
      find.descendant(
        of: fieldFinder,
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(TextField)).height, 47);

    final recentFinder = find.byKey(const ValueKey('search-recent-glass-1'));
    expect(
      tester.widget<GlassSurface>(recentFinder).quality,
      GlassQuality.frosted,
    );
    expect(
      find.descendant(
        of: recentFinder,
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );

    final browseFinder = find.byKey(const ValueKey('search-browse-entry'));
    final browseGlass = find.descendant(
      of: browseFinder,
      matching: find.byType(GlassSurface),
    );
    expect(browseGlass, findsOneWidget);
    expect(
      tester.widget<GlassSurface>(browseGlass).quality,
      GlassQuality.frosted,
    );
  });

  testWidgets('filter chips use the shared glass chip without blur',
      (tester) async {
    await _pumpSearch(tester);

    final selected = tester.widget<GlassFilterChip>(
      find.byKey(const ValueKey('search-filter-chip-top')),
    );
    expect(selected.selected, isTrue);
    expect(selected.semanticsLabel, contains(selected.label));

    final selectedChip = tester.widget<ChoiceChip>(
      find.descendant(
        of: find.byKey(const ValueKey('search-filter-chip-top')),
        matching: find.byType(ChoiceChip),
      ),
    );
    expect(selectedChip.selectedColor, AppGlass.dark.chipSelectedFill);
    expect(selectedChip.side?.color, AppGlass.dark.chipSelectedBorder);

    final subtle = tester.widget<GlassFilterChip>(
      find.byKey(const ValueKey('search-filter-chip-songs')),
    );
    expect(subtle.selected, isFalse);
    final subtleChip = tester.widget<ChoiceChip>(
      find.descendant(
        of: find.byKey(const ValueKey('search-filter-chip-songs')),
        matching: find.byType(ChoiceChip),
      ),
    );
    expect(subtleChip.backgroundColor, AppGlass.dark.chipSubtleFill);
    expect(subtleChip.side?.color, AppGlass.dark.chipSubtleBorder);

    expect(
      tester
          .getSize(find.byKey(const ValueKey('search-filter-chip-top')))
          .height,
      greaterThanOrEqualTo(48),
      reason: 'the chip keeps a 48dp tap target',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('search-filter-chip-top')),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
  });

  testWidgets('result rows are frosted glass and keep metadata',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track],
    );

    final rowFinder = find.byKey(
      const ValueKey('search-track-glass-yt-one-more-time'),
    );
    expect(rowFinder, findsOneWidget);
    expect(
      tester.widget<GlassSurface>(rowFinder).quality,
      GlassQuality.frosted,
    );
    expect(
      find.descendant(
        of: rowFinder,
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );

    expect(find.text('One More Time'), findsOneWidget);
    expect(find.text('Daft Punk'), findsOneWidget);
    expect(find.text('3:20'), findsOneWidget);
    // Only the fixed search field is allowed to blur.
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('result rows use the shared 72dp track row height',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track, _getLucky],
    );

    final first = find.byKey(
      const ValueKey('search-track-glass-yt-one-more-time'),
    );
    final second = find.byKey(
      const ValueKey('search-track-glass-yt-get-lucky'),
    );
    expect(first, findsOneWidget);
    expect(second, findsOneWidget);
    expect(tester.getSize(first).height, AppSizes.trackRowHeight);
    expect(tester.getSize(second).height, AppSizes.trackRowHeight);
  });

  testWidgets('disableAnimations removes every search backdrop filter',
      (tester) async {
    await _pumpSearch(
      tester,
      history: [_history(1, 'daft punk')],
      disableAnimations: true,
    );

    expect(find.byType(BackdropFilter), findsNothing);

    final fieldFinder = find.byKey(const Key('search-field-glass'));
    final surface = tester.widget<Container>(
      find
          .descendant(
            of: fieldFinder,
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(
      decoration.color,
      AppGlass.dark.card.frostedFill(AppColors.dark.surface),
    );
    expect(find.text('daft punk'), findsOneWidget);
  });

  testWidgets('search glass survives text scale 2.0', (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'songs',
      results: [_track],
      textScale: 2.0,
    );

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('search-track-glass-yt-one-more-time')),
      findsOneWidget,
    );
    expect(find.text('One More Time'), findsOneWidget);
  });

  testWidgets('unparseable result stays visible and keeps the count honest',
      (tester) async {
    await _pumpSearch(
      tester,
      query: 'daft punk',
      filter: 'artists',
      results: [
        <String, dynamic>{'unexpected': 'payload'},
      ],
    );

    expect(find.text("This result can't be shown"), findsOneWidget);
    expect(find.text('1 artist'), findsOneWidget);
  });

  testWidgets('focus ring is two layers: focusedBorder + textSecondary',
      (tester) async {
    await _pumpSearch(tester, history: [_history(1, 'daft punk')]);

    expect(find.byKey(const Key('search-focus-outline')), findsNothing);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    final outline = tester.widget<DecoratedBox>(
      find.byKey(const Key('search-focus-outline')),
    );
    final border = (outline.decoration as BoxDecoration).border! as Border;
    expect(border.top.color, AppColors.dark.textSecondary);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(
      (field.decoration!.focusedBorder! as OutlineInputBorder).borderSide.color,
      AppColors.dark.focusedBorder,
    );
  });
}
