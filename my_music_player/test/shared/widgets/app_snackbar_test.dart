import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/shared/widgets/app_chrome_insets.dart';
import 'package:my_music_player/shared/widgets/app_snackbar.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('floating snackbar clears the measured app chrome',
      (tester) async {
    await pumpApp(
      tester,
      AppChromeInsets(
        bottom: 120,
        child: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => AppSnackbar.showSuccess(context, 'Saved'),
                child: const Text('show snackbar'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('show snackbar'));
    await tester.pump();

    final snackbar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackbar.behavior, SnackBarBehavior.floating);
    expect(snackbar.margin, const EdgeInsets.fromLTRB(16, 0, 16, 136));
    expect(find.text('Saved'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
