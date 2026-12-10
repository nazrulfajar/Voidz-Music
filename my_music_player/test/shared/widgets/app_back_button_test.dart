import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:my_music_player/shared/widgets/app_back_button.dart';

import '../../helpers/pump_app.dart';

class _Stub extends StatelessWidget {
  const _Stub(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Center(child: Text(label));
}

Future<GoRouter> _pumpRouter(
  WidgetTester tester, {
  required String initialLocation,
  String fallback = '/library',
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: '/', builder: (_, __) => const _Stub('root')),
      GoRoute(path: '/library', builder: (_, __) => const _Stub('library')),
      GoRoute(
        path: '/detail',
        builder: (_, __) => Scaffold(
          body: Center(
            child: AppBackButton(
              semanticLabel: 'Back',
              fallbackLocation: fallback,
            ),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);

  await pumpApp(
    tester,
    MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('pops when there is history to pop', (tester) async {
    final router = await _pumpRouter(
      tester,
      initialLocation: '/library',
    );
    router.push('/detail');
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(find.text('library'), findsOneWidget);
    expect(find.byType(AppBackButton), findsNothing);
  });

  testWidgets('goes to the safe fallback on a deep link without history',
      (tester) async {
    await _pumpRouter(tester, initialLocation: '/detail');

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(find.text('library'), findsOneWidget);
  });

  testWidgets('explicit handler wins over pop and fallback', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: Center(
          child: AppBackButton(
            semanticLabel: 'Back',
            onPressed: () => taps++,
          ),
        ),
      ),
    );

    await tester.tap(find.byType(AppBackButton));
    expect(taps, 1);
  });

  testWidgets('is labelled, 48dp and blur-free in the glass variant',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpApp(
        tester,
        const Scaffold(
          body: Center(
            child: AppBackButton(
              semanticLabel: 'Back',
              fallbackLocation: '/',
              variant: AppBackVariant.glass,
            ),
          ),
        ),
      );

      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      final size = tester.getSize(find.bySemanticsLabel('Back'));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(find.byType(BackdropFilter), findsNothing);
    } finally {
      semantics.dispose();
    }
  });
}
