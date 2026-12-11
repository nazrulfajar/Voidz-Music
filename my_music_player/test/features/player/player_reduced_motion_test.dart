import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/presentation/widgets/player_artwork.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import '../../helpers/pump_app.dart';

const _track = Track(
  sourceId: 't1',
  title: 'Song',
  artist: 'Artist',
  durationMs: 1000,
  source: TrackSource.local,
);

Widget _artwork(
    {required bool disableAnimations, required VoidCallback onLike}) {
  return Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
      ),
      child: Scaffold(
        body: Center(
          child: DoubleTapArtwork(
            track: _track,
            size: 200,
            onDoubleTap: onLike,
          ),
        ),
      ),
    ),
  );
}

Future<void> _doubleTap(WidgetTester tester) async {
  final target = find.byType(DoubleTapArtwork);
  await tester.tap(target);
  await tester.pump(kDoubleTapMinTime);
  await tester.tap(target);
  await tester.pump();
}

void main() {
  testWidgets('heart overlay animates normally', (tester) async {
    var likes = 0;
    await pumpApp(
        tester, _artwork(disableAnimations: false, onLike: () => likes++));

    await _doubleTap(tester);
    expect(likes, 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion skips the 600ms heart overlay', (tester) async {
    var likes = 0;
    await pumpApp(
        tester, _artwork(disableAnimations: true, onLike: () => likes++));

    await _doubleTap(tester);
    expect(likes, 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.favorite), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
