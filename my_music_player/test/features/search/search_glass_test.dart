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
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/features/search/di/search_providers.dart';
import 'package:my_music_player/features/search/domain/entities/search_history_entry.dart';
import 'package:my_music_player/features/search/domain/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';
import 'package:my_music_player/features/search/presentation/screens/search_screen.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/shared/widgets/app_chrome_insets.dart';
import 'package:my_music_player/shared/widgets/app_empty_state.dart';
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

SearchHistoryEntry _history(int id, String query) {
  return SearchHistoryEntry(
      id: id, query: query, timestamp: DateTime(2026, 11, 3));
}

Future<void> _pumpSearch(
  WidgetTester tester, {
  List<dynamic> results = const [],
  String query = '',
  String filter = 'top',
  List<SearchHistoryEntry> history = const [],
  double textScale = 1.0,
  bool disableAnimations = false,
  double chromeBottom = 0,
  double viewInsetsBottom = 0,
}) async {
  final historyController = _MockSearchHistoryRepository();
  when(() => historyController.delete(any()))
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.clear())
      .thenAnswer((_) async => const Right(null));
  when(() => historyController.watch())
      .thenAnswer((_) => Stream.value(Right(history)));

  final container = ProviderContainer(
    overrides: [
      ...playbackSeamOverrides,
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      searchQueryProvider.overrideWith((ref) => query),
      searchFilterProvider.overrideWith((ref) => filter),
      searchResultsProvider.overrideWith((ref) async => <Object>[...results]),
      searchHistoryRepositoryProvider.overrideWith(
        (ref) => historyController,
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
    ],
  );
  addTearDown(container.dispose);

  Widget child = const SearchScreen();
  if (chromeBottom > 0) {
    child = AppChromeInsets(bottom: chromeBottom, child: child);
  }
  if (disableAnimations) {
    final inner = child;
    child = Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: inner,
      ),
    );
  }
  if (viewInsetsBottom > 0) {
    final inner = child;
    child = Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          viewInsets: EdgeInsets.only(bottom: viewInsetsBottom),
        ),
        child: inner,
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

  testWidgets('focus keeps one 2px ring and the same field size',
      (tester) async {
    await _pumpSearch(tester, history: [_history(1, 'daft punk')]);

    final fieldFinder = find.byKey(const Key('search-field-glass'));
    final idleSize = tester.getSize(fieldFinder);
    expect(find.byKey(const Key('search-focus-outline')), findsNothing);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    // No second outline layer is painted outside the field.
    expect(find.byKey(const Key('search-focus-outline')), findsNothing);
    // Focusing must not resize the field (the ring is painted inside).
    expect(tester.getSize(fieldFinder), idleSize);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    final focused = field.decoration!.focusedBorder! as OutlineInputBorder;
    expect(focused.borderSide.width, 2);
    expect(focused.borderSide.color, AppColors.dark.textSecondary);
    // The single idle ring is the field's own enabled border (the glass
    // card border is disabled for this field so the two do not double up).
    expect(
      (field.decoration!.enabledBorder! as OutlineInputBorder).borderSide.color,
      AppGlass.dark.card.border,
    );
    expect(
      tester.widget<GlassSurface>(fieldFinder).showBorder,
      isFalse,
    );
  });

  testWidgets('keyboard open hides the idle empty panel', (tester) async {
    await _pumpSearch(tester, viewInsetsBottom: 300);

    // The big empty-state panel must not leave a clipped slice covering
    // the search screen while the keyboard is up; the browse section
    // below it moves up into the visible area instead.
    expect(find.byType(AppStatePanel), findsNothing);
    expect(find.text('Browse by source'), findsOneWidget);
  });

  testWidgets('idle browse content scrolls fully above the app chrome',
      (tester) async {
    await _pumpSearch(tester, chromeBottom: 80);

    // The browse heading sits inside the idle scroll view (the empty panel
    // has a scrollable of its own, so resolve the nearest one).
    final scrollable = Scrollable.of(
      tester.element(find.text('Browse by source')),
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));

    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();

    final browse = tester.getRect(
      find.byKey(const ValueKey('search-browse-entry')),
    );
    final viewport = tester.getRect(find.byType(SingleChildScrollView).first);
    expect(
      browse.bottom,
      lessThanOrEqualTo(viewport.bottom - 80),
      reason: 'the idle list reserves the measured chrome at its end',
    );
  });

  testWidgets('submitting whitespace clears the field and restores the hint',
      (tester) async {
    await _pumpSearch(tester);

    // The hint stays mounted while Material fades it out, so read the fade.
    double hintOpacity() {
      final fade = find
          .ancestor(
            of: find.text('Search songs, artists...'),
            matching: find.byType(FadeTransition),
          )
          .first;
      return tester.widget<FadeTransition>(fade).opacity.value;
    }

    expect(hintOpacity(), 1);

    final fieldFinder = find.byType(TextField);
    await tester.enterText(fieldFinder, '   ');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear search'), findsOneWidget);
    expect(hintOpacity(), 0);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(fieldFinder).controller!.text, isEmpty);
    expect(find.byTooltip('Clear search'), findsNothing);
    expect(hintOpacity(), 1);
  });
}
