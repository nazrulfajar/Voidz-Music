import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/main.dart';
import 'package:my_music_player/shared/widgets/app_empty_state.dart';

void main() {
  testWidgets('database init failure shows a themed localized panel',
      (tester) async {
    await tester.pumpWidget(const DatabaseInitErrorApp(locale: Locale('en')));
    await tester.pumpAndSettle();

    expect(find.byType(AppStatePanel), findsOneWidget);
    expect(find.text('Database unavailable'), findsOneWidget);
    expect(find.text('ERR-DB-01'), findsOneWidget);
  });

  testWidgets('database init failure is localized in Indonesian',
      (tester) async {
    await tester.pumpWidget(const DatabaseInitErrorApp(locale: Locale('id')));
    await tester.pumpAndSettle();

    expect(find.text('Database tidak tersedia'), findsOneWidget);
  });
}
