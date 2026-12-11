import 'package:flutter/material.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/features/search/di/search_providers.dart';
import 'package:my_music_player/features/search/domain/entities/search_history_entry.dart';
import 'package:my_music_player/features/search/domain/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';
import 'package:my_music_player/features/search/presentation/screens/search_screen.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';
import 'package:my_music_player/l10n/app_localizations.dart';

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

class _MockSearchHistoryRepository extends Mock
    implements SearchHistoryRepository {}

class _RouteStub extends StatelessWidget {
  const _RouteStub(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}

void main() {
  testWidgets('search idle exposes a browse card that opens the hub',
      (tester) async {
    final historyController = _MockSearchHistoryRepository();
    when(() => historyController.delete(any()))
        .thenAnswer((_) async => const Right(null));
    when(() => historyController.clear())
        .thenAnswer((_) async => const Right(null));
    when(() => historyController.watch())
        .thenAnswer((_) => Stream.value(const Right(<SearchHistoryEntry>[])));

    final router = GoRouter(
      initialLocation: '/search',
      routes: [
        GoRoute(
          path: '/search',
          builder: (context, state) => const SearchScreen(),
        ),
        GoRoute(
          path: '/browse',
          builder: (context, state) => const _RouteStub('browse-route'),
        ),
      ],
    );
    addTearDown(router.dispose);

    final container = ProviderContainer(
      overrides: [
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        searchQueryProvider.overrideWith((ref) => ''),
        searchFilterProvider.overrideWith((ref) => 'top'),
        searchResultsProvider.overrideWith((ref) async => const []),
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

    await pumpApp(
      tester,
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('What do you want to listen to?'), findsOneWidget);
    expect(find.text('Browse by source'), findsOneWidget);
    expect(find.text('Browse sources'), findsOneWidget);

    final browseEntry = find.byKey(const ValueKey('search-browse-entry'));
    await tester.ensureVisible(browseEntry);
    await tester.pumpAndSettle();
    await tester.tap(browseEntry);
    await tester.pumpAndSettle();

    expect(find.text('browse-route'), findsOneWidget);
  });
}
