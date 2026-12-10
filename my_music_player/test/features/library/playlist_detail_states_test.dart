import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:my_music_player/features/library/presentation/providers/playlist_provider.dart';
import 'package:my_music_player/features/library/presentation/screens/playlist_detail_screen.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:my_music_player/shared/widgets/app_empty_state.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets(
      'deep-link error shows the shared panel with retry and a safe back',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final router = GoRouter(
        initialLocation: '/playlist-detail/7',
        routes: [
          GoRoute(
            path: '/library',
            builder: (_, __) => const Center(child: Text('library-route')),
          ),
          GoRoute(
            path: '/playlist-detail/:id',
            builder: (_, __) => const PlaylistDetailScreen(playlistId: 7),
          ),
        ],
      );
      addTearDown(router.dispose);

      await pumpApp(
        tester,
        ProviderScope(
          overrides: [
            playlistByIdProvider.overrideWith(
              (ref, id) async => throw Exception('raw-db-error'),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppErrorState), findsOneWidget);
      expect(find.text('Could not load playlist'), findsOneWidget);
      expect(find.textContaining('raw-db-error'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();
      expect(find.text('library-route'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
