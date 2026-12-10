import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/theme/app_glass.dart';
import 'package:my_music_player/core/theme/app_sizes.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:my_music_player/shared/widgets/app_artwork.dart';
import 'package:my_music_player/shared/widgets/app_list_tile.dart';
import 'package:my_music_player/shared/widgets/glass_surface.dart';

import '../../helpers/pump_app.dart';

void main() {
  Widget subject({
    String title = 'Alpha',
    String subtitle = 'Artist',
    bool isPlaying = false,
    bool isCached = false,
    VoidCallback? onTap,
    Widget? trailing,
    String? semanticLabel,
    bool nowPlayingBelowTitle = false,
  }) {
    return Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 360,
          child: AppTrackTile(
            title: title,
            subtitle: subtitle,
            isPlaying: isPlaying,
            isCached: isCached,
            onTap: onTap,
            trailing: trailing,
            semanticLabel: semanticLabel,
            nowPlayingBelowTitle: nowPlayingBelowTitle,
          ),
        ),
      ),
    );
  }

  testWidgets('uses the shared 48dp artwork and 72dp row contract', (
    tester,
  ) async {
    await pumpApp(tester, subject());

    expect(find.byType(AppArtwork), findsOneWidget);
    expect(tester.getSize(find.byType(AppArtwork)), const Size(48, 48));
    expect(
      tester.getSize(find.byType(AppTrackTile)).height,
      AppSizes.trackRowHeight,
    );
  });

  testWidgets('grows at 200% text scale without clipping or overflow', (
    tester,
  ) async {
    await pumpApp(
      tester,
      subject(
        title: 'A very long song title that must remain readable',
        subtitle: 'A very long artist name that must remain readable',
        isPlaying: true,
        isCached: true,
        trailing: IconButton(
          tooltip: 'Options',
          onPressed: () {},
          icon: const Icon(Icons.more_horiz),
        ),
      ),
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(AppTrackTile)).height,
      greaterThan(AppSizes.trackRowHeight),
    );
    expect(tester.getSize(find.byType(AppArtwork)), const Size(48, 48));
  });

  testWidgets('keeps one-line title at 200% without the wrap opt-in', (
    tester,
  ) async {
    await pumpApp(
      tester,
      subject(title: 'Morning Glass'),
      textScale: 2,
    );

    final title = tester.widget<Text>(find.text('Morning Glass'));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps tap, downloaded, and now-playing semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;

    await pumpApp(
      tester,
      subject(
        isPlaying: true,
        isCached: true,
        onTap: () => taps++,
      ),
    );

    final context = tester.element(find.byType(AppTrackTile));
    final l10n = AppLocalizations.of(context);
    expect(find.bySemanticsLabel(l10n.commonDownloaded), findsOneWidget);
    expect(find.bySemanticsLabel(l10n.commonNowPlaying), findsOneWidget);

    await tester.tap(find.text('Alpha'));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('now-playing badge below title keeps title width', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpApp(
        tester,
        subject(
          title: 'Morning Glass',
          isPlaying: true,
          nowPlayingBelowTitle: true,
        ),
        textScale: 2,
      );

      expect(find.byType(NowPlayingBadge), findsOneWidget);
      expect(find.byIcon(Icons.equalizer), findsWidgets);
      final context = tester.element(find.byType(AppTrackTile));
      final l10n = AppLocalizations.of(context);
      expect(find.bySemanticsLabel(l10n.commonNowPlaying), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(NowPlayingBadge)).dy,
        greaterThan(tester.getTopLeft(find.text('Morning Glass')).dy),
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('replacement semantics do not duplicate visible text', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(
      tester,
      subject(semanticLabel: 'Play Alpha by Artist'),
    );

    expect(
      tester.getSemantics(find.byType(AppTrackTile)).label,
      'Play Alpha by Artist',
    );
    semantics.dispose();
  });

  testWidgets('keeps its ink material inside frosted glass', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 360,
            child: GlassSurface.card(
              quality: GlassQuality.frosted,
              child: AppTrackTile(
                title: 'Alpha',
                subtitle: 'Artist',
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Alpha'));
    expect(taps, 1);
  });

  testWidgets('keeps the same metrics in light and dark themes',
      (tester) async {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await pumpApp(tester, subject(), themeMode: mode);
      expect(
        tester.getSize(find.byType(AppTrackTile)).height,
        AppSizes.trackRowHeight,
      );
      expect(tester.getSize(find.byType(AppArtwork)), const Size(48, 48));
    }
  });
}
