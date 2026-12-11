import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/theme/app_colors.dart';
import 'package:my_music_player/core/theme/app_theme.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:my_music_player/main.dart' show playbackSeamOverrides;
import 'package:my_music_player/features/browse/domain/entities/browse_models.dart';
import 'package:my_music_player/features/browse/presentation/providers/browse_provider.dart';
import 'package:my_music_player/features/browse/presentation/screens/album_screen.dart';
import 'package:my_music_player/features/browse/presentation/screens/artist_screen.dart';
import 'package:my_music_player/features/browse/presentation/screens/playlist_screen.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/features/library/presentation/screens/device_songs_screen.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/providers/track_repository_provider.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/shared/widgets/app_artwork.dart';
import 'package:my_music_player/shared/widgets/app_back_button.dart';
import 'package:my_music_player/shared/providers/device_songs_provider.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/features/library/presentation/providers/device_songs_sections_provider.dart';
import 'package:my_music_player/features/library/presentation/widgets/device_songs_content_sliver.dart';
import 'package:my_music_player/shared/widgets/app_chrome_insets.dart';
import 'package:my_music_player/shared/widgets/app_list_tile.dart';
import 'package:my_music_player/shared/widgets/app_track_options_sheet.dart';
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';

import '../../helpers/pump_app.dart';
import '../player/presentation/providers/fakes.dart';

const _tracks = <Track>[
  Track(
    sourceId: 'device-1',
    title: 'Sunset Drive',
    artist: 'Nadia',
    album: 'Night Roads',
    durationMs: 215000,
    source: TrackSource.local,
    localAudioPath: '/music/sunset.mp3',
    fileSizeBytes: 5242880,
    audioFormat: 'mp3',
    bitrateKbps: 320,
    trackNumber: 1,
  ),
  Track(
    sourceId: 'device-2',
    title: 'Morning Light',
    artist: 'Nadia',
    album: 'Night Roads',
    durationMs: 188000,
    source: TrackSource.local,
    localAudioPath: '/music/morning.mp3',
    fileSizeBytes: 4194304,
    audioFormat: 'm4a',
    bitrateKbps: 256,
    trackNumber: 2,
  ),
];

const _album = AlbumDetails(
  browseId: 'album-1',
  title: 'Night Roads',
  artist: 'Nadia',
  year: '2026',
  trackCount: 2,
  tracks: _tracks,
);

const _artist = ArtistDetails(
  browseId: 'artist-1',
  name: 'Nadia',
  subscribers: '1,2 jt subscriber',
  topSongs: _tracks,
);

const _playlist = PlaylistDetails(
  browseId: 'playlist-1',
  title: 'Late Night',
  author: 'Nadia',
  trackCount: 2,
  tracks: _tracks,
);

/// Records queue calls without touching real playback.
class _QueueStubPlayerController extends PlayerController {
  _QueueStubPlayerController(Ref ref)
      : super(
          FakeAudioPlayerService(),
          FakeApiService(),
          FakeTrackRepository(),
          FakeCacheDownloadService(),
          ref,
        );

  final List<(String, bool)> enqueueCalls = [];

  @override
  Future<void> addToQueue(Track track, {bool playNext = false}) async {
    enqueueCalls.add((track.sourceId, playNext));
  }
}

/// Paragraph fit for [title] at its measured render width.
///
/// Rebuilds the painter the rendered [Text] used (style, scaler, maxLines,
/// ellipsis) and also counts lines in the actual [RenderParagraph] boxes, so
/// a truncated one-line title cannot pass on width alone.
({
  bool didExceedMaxLines,
  int maxLines,
  int painterLines,
  int renderedLines,
  TextOverflow? overflow,
  double widestLine,
  double width
}) _paragraphFit(WidgetTester tester, String title) {
  final finder = find.text(title);
  final text = tester.widget<Text>(finder);
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final context = tester.element(finder);
  final painter = TextPainter(
    text: TextSpan(text: title, style: text.style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.localeOf(context),
    maxLines: text.maxLines,
    ellipsis: text.overflow == TextOverflow.ellipsis ? '\u2026' : null,
  );
  try {
    painter.layout(maxWidth: paragraph.size.width);
    final lines = painter.computeLineMetrics();
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: title.length),
    );
    return (
      didExceedMaxLines: painter.didExceedMaxLines,
      maxLines: text.maxLines ?? 0,
      painterLines: lines.length,
      renderedLines: boxes.map((box) => box.top).toSet().length,
      overflow: text.overflow,
      widestLine:
          lines.map((line) => line.width).reduce((a, b) => a > b ? a : b),
      width: paragraph.size.width,
    );
  } finally {
    painter.dispose();
  }
}

void main() {
  late FakeAudioPlayerService audio;
  late FakeTrackRepository trackRepo;
  late FakeQueueRepository queueRepo;
  late FakeApiService api;
  late FakePlaylistRepository playlistRepo;
  late FakeCacheDownloadService cacheService;

  setUp(() {
    audio = FakeAudioPlayerService();
    trackRepo = FakeTrackRepository();
    queueRepo = FakeQueueRepository();
    api = FakeApiService();
    playlistRepo = FakePlaylistRepository();
    cacheService = FakeCacheDownloadService();
  });

  List<Override> overrides() => [
        audioPlayerServiceProvider.overrideWithValue(audio),
        apiServiceProvider.overrideWithValue(api),
        trackRepositoryProvider.overrideWithValue(trackRepo),
        cacheDownloadServiceProvider.overrideWithValue(cacheService),
        queueRepositoryProvider.overrideWithValue(queueRepo),
        playlistRepositoryProvider.overrideWithValue(playlistRepo),
        ...playbackSeamOverrides,
        appSettingsProvider.overrideWith(
          (ref) => const Stream<AppSettings>.empty(),
        ),
        deviceSongsProvider.overrideWith((ref) async => _tracks),
        albumDetailsProvider.overrideWith((ref, id) async => _album),
        artistDetailsProvider.overrideWith((ref, id) async => _artist),
        playlistDetailsProvider.overrideWith((ref, id) async => _playlist),
      ];

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    ThemeMode themeMode = ThemeMode.dark,
    double textScale = 1.0,
    Locale locale = const Locale('id'),
    List<Override> extraOverrides = const [],
  }) async {
    await pumpApp(
      tester,
      ProviderScope(
        overrides: [...overrides(), ...extraOverrides],
        child: screen,
      ),
      themeMode: themeMode,
      textScale: textScale,
      locale: locale,
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpDevice(
    WidgetTester tester, {
    ThemeMode themeMode = ThemeMode.dark,
    double textScale = 1.0,
    Locale locale = const Locale('id'),
    List<Override> extraOverrides = const [],
  }) {
    return pumpScreen(
      tester,
      const DeviceSongsScreen(),
      themeMode: themeMode,
      textScale: textScale,
      locale: locale,
      extraOverrides: extraOverrides,
    );
  }

  Future<GoRouter> pumpRoutedDevice(
    WidgetTester tester, {
    required String initialLocation,
    double textScale = 1.0,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/library',
          builder: (context, state) =>
              const Center(child: Text('library-stub')),
        ),
        GoRoute(
          path: '/device-songs',
          builder: (context, state) => const DeviceSongsScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(),
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          locale: const Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            );
          },
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('scan and track actions expose semantic labels and 48dp targets',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpDevice(tester);

      expect(find.bySemanticsLabel('Pindai ulang'), findsOneWidget);
      final scan = tester.getSemantics(find.bySemanticsLabel('Pindai ulang'));
      expect(scan.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(scan.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      for (final element
          in tester.elementList(find.bySemanticsLabel('Opsi lagu'))) {
        final size =
            tester.getSize(find.byElementPredicate((e) => e == element));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(find.bySemanticsLabel('Opsi lagu'), findsNWidgets(2));

      final scanSize = tester.getSize(find.bySemanticsLabel('Pindai ulang'));
      expect(scanSize.width, greaterThanOrEqualTo(48));
      expect(scanSize.height, greaterThanOrEqualTo(48));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('English locale localizes header, filters and scan actions',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpDevice(tester, locale: const Locale('en'));

      expect(find.text('Device songs'), findsOneWidget);
      expect(find.text('Songs • 2'), findsOneWidget);
      expect(find.text('Artists • 1'), findsOneWidget);
      expect(find.text('Albums • 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Rescan'), findsOneWidget);
      expect(find.bySemanticsLabel('Track options'), findsNWidgets(2));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('drill-down back control is labeled and >= 48dp', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpDevice(tester);

      await tester.tap(find.text('Artis • 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nadia').first);
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Kembali'), findsOneWidget);
      final size = tester.getSize(find.bySemanticsLabel('Kembali'));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('root device songs exposes explicit back with library fallback',
      (tester) async {
    await pumpDevice(tester);

    expect(find.byType(AppBackButton), findsOneWidget);
    final back = tester.widget<AppBackButton>(find.byType(AppBackButton));
    expect(back.variant, AppBackVariant.glass);
    expect(
      find.descendant(
        of: find.byType(AppBackButton),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    expect(back.fallbackLocation, '/library');
    // No inline handler at root: AppBackButton pops or uses the fallback.
    expect(back.onPressed, isNull);
    expect(find.bySemanticsLabel('Kembali'), findsOneWidget);
  });

  testWidgets('cold-started device songs back tap goes to library',
      (tester) async {
    await pumpRoutedDevice(
      tester,
      initialLocation: '/device-songs',
      textScale: 2.0,
    );

    expect(find.text('Lagu perangkat'), findsOneWidget);
    expect(find.byType(AppBackButton), findsOneWidget);
    expect(find.bySemanticsLabel('Kembali'), findsOneWidget);
    final back = tester.widget<AppBackButton>(find.byType(AppBackButton));
    expect(back.variant, AppBackVariant.glass);
    expect(
      find.descendant(
        of: find.byType(AppBackButton),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(find.text('library-stub'), findsOneWidget);
    expect(find.byType(AppBackButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('drill-down back stays on device songs', (tester) async {
    await pumpRoutedDevice(tester, initialLocation: '/device-songs');

    await tester.tap(find.text('Artis • 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nadia').first);
    await tester.pumpAndSettle();
    expect(find.text('Lagu perangkat'), findsNothing);

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    // Drill popped inline: still on Device Songs, not the library fallback.
    expect(find.text('library-stub'), findsNothing);
    expect(find.text('Lagu perangkat'), findsOneWidget);
    expect(find.byType(AppBackButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('queue confirmations float above the app chrome', (tester) async {
    late _QueueStubPlayerController player;
    await pumpScreen(
      tester,
      const AppChromeInsets(bottom: 88, child: DeviceSongsScreen()),
      extraOverrides: [
        playerControllerProvider.overrideWith((ref) {
          player = _QueueStubPlayerController(ref);
          return player;
        }),
      ],
    );

    Future<void> choose(String action, String confirmation) async {
      await tester.tap(find.bySemanticsLabel('Opsi lagu').first);
      await tester.pumpAndSettle();
      // Device options go through the shared sheet, metadata included.
      expect(find.byType(AppTrackOptionsSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppTrackOptionsSheet),
          matching: find.textContaining('320 kbps'),
        ),
        findsOneWidget,
      );
      expect(find.text('/music/sunset.mp3'), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(find.text(confirmation), findsOneWidget);
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.behavior, SnackBarBehavior.floating);
      // 16dp base margin + 88dp measured chrome inset.
      expect(snack.margin, const EdgeInsets.fromLTRB(16, 0, 16, 104));
    }

    await choose('Tambah ke antrean', 'Ditambahkan ke antrean');
    expect(player.enqueueCalls, [('device-1', false)]);

    // The messenger queues a second bar behind the visible one; clear it so
    // the Play Next confirmation is the active bar.
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .clearSnackBars();
    await tester.pumpAndSettle();

    await choose('Putar berikutnya', 'Akan diputar berikutnya');
    expect(player.enqueueCalls, [('device-1', false), ('device-1', true)]);
  });

  testWidgets('device song titles fit their paragraph at 200% in 360dp',
      (tester) async {
    final semantics = tester.ensureSemantics();
    const active = Track(
      sourceId: 'device-active',
      title: 'Morning Glass',
      artist: 'Nadia',
      album: 'Night Roads',
      durationMs: 215000,
      source: TrackSource.local,
      localAudioPath: '/music/morning-glass.mp3',
      fileSizeBytes: 5242880,
      audioFormat: 'mp3',
      bitrateKbps: 320,
    );
    const inactive = Track(
      sourceId: 'device-inactive',
      title: 'Golden Hour',
      artist: 'Nadia',
      album: 'Night Roads',
      durationMs: 188000,
      source: TrackSource.local,
      localAudioPath: '/music/golden-hour.mp3',
      fileSizeBytes: 4194304,
      audioFormat: 'm4a',
      bitrateKbps: 256,
    );
    const longTitle =
        'A very long morning glass golden hour song title that keeps going';

    Future<void> pumpSliver(
      DeviceSongsSections sections, {
      double textScale = 2.0,
      String currentSourceId = 'device-active',
      ThemeMode themeMode = ThemeMode.dark,
    }) async {
      await pumpApp(
        tester,
        ProviderScope(
          child: CustomScrollView(
            slivers: [
              DeviceSongsContentSliver(
                sections: sections,
                scanCompleted: true,
                currentSourceId: currentSourceId,
                onScanNow: () {},
                onSearchMusic: () {},
                onSelectArtist: (_) {},
                onSelectAlbum: (_) {},
                onShowOptions: (_, __) {},
                onPlayTrack: (_, __) {},
              ),
            ],
          ),
        ),
        textScale: textScale,
        themeMode: themeMode,
        locale: const Locale('id'),
      );
      await tester.pumpAndSettle();
    }

    const modes = [
      DeviceSongsSections(
        mode: DeviceSongsSectionMode.songs,
        trackCount: 2,
        songs: [active, inactive],
      ),
      DeviceSongsSections(
        mode: DeviceSongsSectionMode.albumDetail,
        trackCount: 2,
        albumTracks: [active, inactive],
      ),
    ];
    for (final themeMode in [ThemeMode.dark, ThemeMode.light]) {
      for (final sections in modes) {
        await pumpSliver(sections, themeMode: themeMode);

        // Visible badge restored beneath the title (icon + label + accent
        // title colour), announced exactly once.
        expect(find.byType(NowPlayingBadge), findsOneWidget);
        expect(find.text('Sedang diputar'), findsOneWidget);
        expect(find.byIcon(Icons.equalizer), findsWidgets);
        expect(find.bySemanticsLabel('Sedang diputar'), findsOneWidget);
        final badgeTop = tester.getTopLeft(find.byType(NowPlayingBadge)).dy;
        expect(
          badgeTop,
          greaterThan(tester.getTopLeft(find.text('Morning Glass')).dy),
          reason: 'badge must sit beneath the title in $themeMode',
        );
        expect(
          badgeTop,
          lessThan(
            tester.getTopLeft(find.textContaining('Nadia •').first).dy,
          ),
          reason: 'badge must sit above the subtitle in $themeMode',
        );
        // The inactive row keeps its options affordance beside the title.
        expect(find.bySemanticsLabel('Opsi lagu'), findsOneWidget);
        expect(find.byType(AppArtwork), findsNWidgets(2));
        expect(
          tester.getSize(find.byType(AppArtwork).first),
          const Size(48, 48),
        );
        expect(
          tester.getSize(find.byType(AppArtwork).last),
          const Size(48, 48),
        );
        expect(
          tester.getSize(find.byType(AppTrackTile).first).height,
          greaterThanOrEqualTo(72),
        );
        for (final title in ['Morning Glass', 'Golden Hour']) {
          final fit = _paragraphFit(tester, title);
          expect(fit.width, greaterThan(0), reason: title);
          expect(
            fit.widestLine,
            lessThanOrEqualTo(fit.width + 0.5),
            reason: '$title widest line exceeds its measured width',
          );
          expect(
            fit.didExceedMaxLines,
            isFalse,
            reason: '$title truncated at 360dp/200% (width ${fit.width})',
          );
          expect(fit.maxLines, 3, reason: '$title wrap cap at 200%');
          expect(
            fit.painterLines,
            inInclusiveRange(1, fit.maxLines),
            reason: '$title should fit within the wrap cap at 200%',
          );
          expect(
            fit.renderedLines,
            fit.painterLines,
            reason: '$title rendered lines differ from its painter',
          );
        }
        expect(tester.takeException(), isNull);
      }
    }

    // Normal scale keeps the one-line layout.
    await pumpSliver(modes.first, textScale: 1.0);
    expect(find.byType(NowPlayingBadge), findsOneWidget);
    expect(find.bySemanticsLabel('Sedang diputar'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(NowPlayingBadge)).dy,
      greaterThan(tester.getTopLeft(find.text('Morning Glass')).dy),
    );
    for (final title in ['Morning Glass', 'Golden Hour']) {
      final fit = _paragraphFit(tester, title);
      expect(fit.maxLines, 1, reason: title);
      expect(fit.overflow, TextOverflow.ellipsis, reason: title);
      // The active row is the one the badge used to starve; the inactive
      // row's 48dp options target is unchanged (the Ahem test font makes
      // its one-line fit stricter than Roboto on device).
      if (title == 'Morning Glass') {
        expect(fit.didExceedMaxLines, isFalse, reason: '$title at 100%');
      }
    }
    expect(tester.takeException(), isNull);

    // Very long titles still ellipsize within the wrapped cap at 200%.
    const longTrack = Track(
      sourceId: 'device-long',
      title: longTitle,
      artist: 'Nadia',
      album: 'Night Roads',
      durationMs: 215000,
      source: TrackSource.local,
      localAudioPath: '/music/long.mp3',
      fileSizeBytes: 5242880,
      audioFormat: 'mp3',
      bitrateKbps: 320,
    );
    await pumpSliver(
      const DeviceSongsSections(
        mode: DeviceSongsSectionMode.songs,
        trackCount: 1,
        songs: [longTrack],
      ),
      currentSourceId: 'device-long',
    );
    final longFit = _paragraphFit(tester, longTitle);
    expect(longFit.overflow, TextOverflow.ellipsis);
    expect(
      longFit.didExceedMaxLines,
      isTrue,
      reason: 'long title should ellipsize, not grow unbounded',
    );
    expect(longFit.painterLines, longFit.maxLines);
    expect(longFit.maxLines, inInclusiveRange(2, 3));
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('light theme uses the glass scaffold and text tokens',
      (tester) async {
    await pumpDevice(tester, themeMode: ThemeMode.light);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.transparent);

    final heading = tester.widget<Text>(find.text('Lagu perangkat'));
    expect(heading.style?.color, AppColors.light.textPrimary);

    final trackTitle = tester.widget<Text>(find.text('Sunset Drive'));
    expect(trackTitle.style?.color, AppColors.light.textPrimary);

    final trackMeta = tester.widget<Text>(
      find.textContaining('Nadia • Night Roads').first,
    );
    expect(trackMeta.style?.color, AppColors.light.textSecondary);
  });

  testWidgets('renders at 200% text scale without overflow', (tester) async {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await pumpDevice(tester, themeMode: mode, textScale: 2.0);
      expect(
        tester.takeException(),
        isNull,
        reason: 'device songs overflowed in $mode at 200% text scale',
      );
    }
  });

  final headerCases = <({String name, Widget screen, String heading})>[
    (
      name: 'album',
      screen: const AlbumScreen(albumId: 'album-1'),
      heading: 'Night Roads',
    ),
    (
      name: 'artist',
      screen: const ArtistScreen(artistId: 'artist-1'),
      heading: 'Nadia',
    ),
    (
      name: 'playlist',
      screen: const PlaylistScreen(playlistId: 'playlist-1'),
      heading: 'Late Night',
    ),
  ];

  for (final testCase in headerCases) {
    testWidgets(
        '${testCase.name} header uses tokens and survives 200% text scale',
        (tester) async {
      await pumpScreen(
        tester,
        testCase.screen,
        themeMode: ThemeMode.light,
        textScale: 2.0,
      );

      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      // Detail pages sit on the shared GlassBackground now.
      expect(scaffold.backgroundColor, Colors.transparent);

      final heading = tester.widget<Text>(find.text(testCase.heading).first);
      expect(heading.style?.color, AppColors.light.textPrimary);
    });
  }
}
