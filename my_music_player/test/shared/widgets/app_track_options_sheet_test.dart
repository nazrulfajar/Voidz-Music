import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/core/theme/app_radius.dart';
import 'package:my_music_player/shared/widgets/app_track_options_sheet.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('shared sheet runs the action after popping and shows footer',
      (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAppTrackOptionsSheet(
                context,
                actions: [
                  AppTrackOptionAction(
                    icon: Icons.play_arrow,
                    label: 'Play',
                    onTap: () => taps++,
                  ),
                  AppTrackOptionAction(
                    icon: Icons.queue_music,
                    label: 'Add to queue',
                    onTap: () => taps += 10,
                  ),
                ],
                footer: const Text('technical metadata'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(AppTrackOptionsSheet), findsOneWidget);
    expect(find.text('technical metadata'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Add to queue'), findsOneWidget);

    // Sheet surface follows the shared panel token geometry.
    final surface = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(AppTrackOptionsSheet),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = surface.decoration as BoxDecoration?;
    expect(decoration?.color, AppColors.dark.panel);
    expect(
      decoration?.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
    );

    await tester.tap(find.text('Add to queue'));
    await tester.pumpAndSettle();

    expect(taps, 10);
    expect(find.byType(AppTrackOptionsSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
