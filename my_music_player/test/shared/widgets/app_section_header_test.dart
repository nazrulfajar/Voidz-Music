import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/shared/widgets/app_section_header.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('action meets the 48dp touch target and fires', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: AppSectionHeader(
          title: 'Recently played',
          actionLabel: 'See all',
          onAction: () => taps++,
        ),
      ),
    );

    expect(find.text('RECENTLY PLAYED'), findsOneWidget);
    final target = find.text('See all');
    expect(target, findsOneWidget);

    final targetSize = tester.getSize(
      find.ancestor(of: target, matching: find.byType(TextButton)),
    );
    expect(targetSize.height, greaterThanOrEqualTo(48));
    expect(targetSize.width, greaterThanOrEqualTo(48));

    await tester.tap(target);
    expect(taps, 1);
  });

  testWidgets('header without an action renders only the title',
      (tester) async {
    await pumpApp(
      tester,
      const Scaffold(body: AppSectionHeader(title: 'Queue')),
    );

    expect(find.text('QUEUE'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });
}
