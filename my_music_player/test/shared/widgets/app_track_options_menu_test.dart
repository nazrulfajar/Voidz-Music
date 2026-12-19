import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/widgets/app_track_options_menu.dart';

import '../../helpers/pump_app.dart';

const _track = Track(
  sourceId: 't1',
  title: 'Song',
  artist: 'Artist',
  durationMs: 1000,
  source: TrackSource.local,
);

void main() {
  testWidgets('always offers add-to-playlist and a 48dp target',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpApp(
        tester,
        const Scaffold(
          body: Center(
            child: AppTrackOptionsMenu(
              track: _track,
              tooltip: 'Track options',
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
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('like entry appears only when the caller owns it',
      (tester) async {
    var likes = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: Center(
          child: AppTrackOptionsMenu(
            track: _track,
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
            track: _track,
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
