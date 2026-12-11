import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/shared/widgets/app_track_options_menu.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('add-to-playlist runs the caller action and a 48dp target',
      (tester) async {
    var added = 0;
    final semantics = tester.ensureSemantics();
    try {
      await pumpApp(
        tester,
        Scaffold(
          body: Center(
            child: AppTrackOptionsMenu(
              tooltip: 'Track options',
              onAddToPlaylist: () => added++,
            ),
          ),
        ),
      );

      final target = find.byTooltip('Track options');
      expect(target, findsOneWidget);
      final size = tester.getSize(find.byType(AppTrackOptionsMenu));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(find.text('Remove from playlist'), findsNothing);

      await tester.tap(find.text('Add to playlist'));
      await tester.pumpAndSettle();
      expect(added, 1);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('overflow trigger is hidden without any caller action',
      (tester) async {
    await pumpApp(
      tester,
      const Scaffold(
        body: Center(
          child: AppTrackOptionsMenu(tooltip: 'Track options'),
        ),
      ),
    );

    // No enabled-but-empty popup: an unbound host shows no affordance.
    expect(find.byType(AppTrackOptionsMenu), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byTooltip('Track options'), findsNothing);
    expect(find.bySemanticsLabel('Track options'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('like entry appears only when the caller owns it',
      (tester) async {
    var likes = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: Center(
          child: AppTrackOptionsMenu(
            likeLabel: 'Unlike',
            onLike: () => likes++,
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Like'), findsNothing);
    expect(find.text('Unlike'), findsOneWidget);

    await tester.tap(find.text('Unlike'));
    await tester.pumpAndSettle();

    expect(likes, 1);
  });

  testWidgets('remove entry appears only when the caller owns removal',
      (tester) async {
    var removed = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: Center(
          child: AppTrackOptionsMenu(
            onRemove: () => removed++,
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from playlist'));
    await tester.pumpAndSettle();

    expect(removed, 1);
  });
}
