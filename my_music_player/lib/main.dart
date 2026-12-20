import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'core/utils/app_logger.dart';
import 'shared/widgets/app_chrome.dart';
import 'shared/widgets/app_empty_state.dart';
import 'shared/providers/add_to_playlist_provider.dart';
import 'shared/providers/cache_maintenance_provider.dart';
import 'shared/providers/track_repository_provider.dart';
import 'shared/providers/cache_stats_provider.dart';
import 'shared/playback/playback_providers.dart';
import 'features/player/presentation/widgets/mini_player.dart';
import 'features/library/di/library_providers.dart';
import 'features/library/presentation/widgets/add_to_playlist_sheet.dart';
import 'core/constants/enums.dart';
import 'features/cache/data/datasources/cache_maintenance.dart';
import 'features/cache/di/cache_providers.dart';
import 'features/cache/domain/usecases/cache_manager.dart'
    show defaultMaxCacheSizeBytes;
import 'features/cache/domain/usecases/get_cache_stats.dart';
import 'features/lyrics/di/lyrics_providers.dart';
import 'features/settings/data/database_schema_migration.dart';
import 'features/settings/data/cache_migration.dart';
import 'features/player/data/datasources/audio_player_service.dart';
import 'shared/data/models/track_model.dart';
import 'features/player/data/models/queue_state_model.dart';
import 'features/player/data/models/queue_item_model.dart';
import 'features/settings/data/models/app_settings_model.dart';
import 'core/errors/repository_guard.dart';
import 'features/settings/di/settings_providers.dart';
import 'features/settings/presentation/providers/settings_provider.dart'
    show themeModeProvider;
import 'shared/providers/app_settings_provider.dart';
import 'features/player/presentation/providers/player_controller.dart';
import 'features/player/presentation/providers/player_progress_provider.dart';
import 'features/lyrics/data/models/lyrics_cache_model.dart';
import 'features/library/data/models/playlist_model.dart';
import 'features/library/data/models/playlist_track_model.dart';
import 'features/library/data/mix_history_reader.dart';
import 'shared/providers/mix_history_provider.dart';
import 'shared/data/models/play_history_model.dart';
import 'features/search/data/models/search_history_model.dart';
import 'features/player/data/repositories/track_repository_impl.dart'
    show TrackRepositoryImpl;
import 'features/cache/data/datasources/thumbnail_upgrade_service.dart';
import 'core/providers/isar_provider.dart';
import 'core/network/local_proxy_server.dart';
import 'l10n/app_localizations.dart';

/// Resolves the locale passed to `MaterialApp`.
///
/// [AppLanguageMode.system] follows the platform when at least one platform
/// locale is supported. Unsupported platform locales fall back to English.
/// Explicit choices always return their locale.
Locale? resolveAppLocale(
  AppLanguageMode mode, {
  List<Locale>? platformLocales,
}) {
  switch (mode) {
    case AppLanguageMode.system:
      final locales = platformLocales;
      if (locales == null || locales.isEmpty) {
        return null;
      }
      final hasSupportedLocale = locales.any(
        (platformLocale) => AppLocalizations.supportedLocales.any(
          (supportedLocale) =>
              supportedLocale.languageCode == platformLocale.languageCode,
        ),
      );
      return hasSupportedLocale ? null : const Locale('en');
    case AppLanguageMode.english:
      return const Locale('en');
    case AppLanguageMode.indonesian:
      return const Locale('id');
  }
}

/// Production bindings for the shared playback seam.
///
/// Each override watches the one existing `playerControllerProvider`, so
/// the shared state/commands/headers providers delegate to the same
/// controller instance — no second notifier, no mirrored state. Progress
/// delegates the same way to the existing `playerProgressProvider`.
/// Cache targets delegate to the one existing cache download service,
/// so there is still a single downloads owner. The history sink
/// delegates to the one existing library playlist repository, folding
/// its failure through `orThrow` exactly as the player controller did,
/// so the recorder still logs it and bumps the history revisions.
/// Tests that stub `playerControllerProvider` spread this list to drive
/// the seam through their stub.
final List<Override> playbackSeamOverrides = [
  playbackStateProvider.overrideWith(
    (ref) => ref.watch(playerControllerProvider),
  ),
  playbackProgressProvider.overrideWith(
    (ref) => ref.watch(playerProgressProvider),
  ),
  playbackCommandsProvider.overrideWith(
    (ref) => ref.watch(playerControllerProvider.notifier),
  ),
  playbackHeadersProvider.overrideWith(
    (ref) => ref.watch(playerControllerProvider.notifier).getHeaders,
  ),
  playbackCacheTargetsProvider.overrideWith(
    (ref) => ref.watch(cacheDownloadServiceProvider),
  ),
  playHistorySinkProvider.overrideWith((ref) {
    final playlistRepository = ref.watch(playlistRepositoryProvider);
    return (sourceId) async {
      (await playlistRepository.addToPlayHistory(sourceId)).orThrow();
    };
  }),
];

/// Production binding for the cache feature's silent lyrics prefetch.
///
/// The cache owns only the nullable [silentLyricsPrefetchProvider] slot;
/// this composition-root override binds it to the one real
/// `lyricsRepositoryProvider`, folding its `Either` to a loggable
/// `Failure?` so the cache download path stays lyrics-agnostic.
final silentLyricsPrefetchOverride =
    silentLyricsPrefetchProvider.overrideWith((ref) {
  final lyricsRepository = ref.watch(lyricsRepositoryProvider);
  return (track) async {
    final lyrics = await lyricsRepository.getLyrics(
      track.sourceId,
      track.title,
      track.artist,
    );
    return lyrics.fold((failure) => failure, (_) => null);
  };
});

/// Production binding for the shared read-only settings seam.
///
/// Delegates to the one existing typed SettingsRepository.watch
/// stream: orThrow surfaces a typed failure as AsyncError while
/// cancellation propagates untouched. The shared provider identity
/// itself stays write-free; settings writes remain on the settings
/// feature's private controller.
/// Production binding for the shared cache-maintenance seam.
///
/// Delegates to the one existing `cacheManagerProvider`, so typed
/// external callers (settings clear-all, downloaded-row removal) act on
/// the identical manager the cache feature evicts with — no second
/// manager, and the shared provider identity stays feature-free.
final cacheMaintenanceOverride = cacheMaintenanceProvider.overrideWith(
  (ref) => ref.watch(cacheManagerProvider),
);

final appSettingsOverride = appSettingsProvider.overrideWith((ref) {
  return ref
      .watch(settingsRepositoryProvider)
      .watch()
      .map((result) => result.orThrow());
});

/// Production binding for the shared read-only cache-stats seam.
///
/// Delegates to the cache-owned GetCacheStats loader: the live
/// settings quota and the injected file probe are read exactly as
/// the former cache presentation provider read them, orThrow
/// surfaces a typed failure as AsyncError, and cancellation
/// propagates untouched. The shared provider identity stays
/// read-only; cache clearing/removal stays on the cache feature.
final cacheStatsOverride = cacheStatsProvider.overrideWith((ref) async {
  final trackRepository = ref.watch(trackRepositoryProvider);
  int maxCacheSizeBytes() =>
      ref.read(appSettingsProvider).value?.maxCacheSizeBytes ??
      defaultMaxCacheSizeBytes;
  return (await GetCacheStats(
    trackRepository,
    maxCacheSizeBytes: maxCacheSizeBytes,
    fileProbe: ref.read(cacheFileProbeProvider),
  )())
      .orThrow();
});

// Keep retry decisions with explicit UI actions and the network layer.
Duration? manualRetry(int retryCount, Object error) => null;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Start the local proxy server for ExoPlayer — non-blocking with timeout
  try {
    await LocalProxyServer.instance.start().timeout(const Duration(seconds: 5));
  } catch (e) {
    appLogger.d('LocalProxyServer start failed (non-fatal): $e');
  }

  // Notification permission (Android 13+) is requested on the first
  // playback in PlayerController, not at startup.
  // Initialize JustAudioBackground for background playback — premium MediaStyle (artcover + 3 controls)
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId:
          'io.github.nazrulfajar.voidzmusic.channel.audio',
      androidNotificationChannelName: 'Audio playback',
      androidNotificationChannelDescription:
          'Playback controls for Voidz Music',
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: false,
      androidShowNotificationBadge: true,
      androidStopForegroundOnPause: true,
      artDownscaleWidth: 300,
      artDownscaleHeight: 300,
      preloadArtwork: true,
      fastForwardInterval: const Duration(seconds: 10),
      rewindInterval: const Duration(seconds: 10),
    ).timeout(const Duration(seconds: 5));
  } catch (e) {
    appLogger.d('JustAudioBackground init failed (non-fatal): $e');
  }

  // Initialize Isar DB with timeout — critical, but don't hang splash forever
  late Isar isar;
  try {
    final dir = await getApplicationDocumentsDirectory()
        .timeout(const Duration(seconds: 5));
    isar = await Isar.open(
      [
        TrackModelSchema,
        QueueStateModelSchema,
        QueueItemModelSchema,
        AppSettingsModelSchema,
        LyricsCacheModelSchema,
        PlaylistModelSchema,
        PlaylistTrackModelSchema,
        PlayHistoryModelSchema,
        SearchHistoryModelSchema,
      ],
      directory: dir.path,
    ).timeout(const Duration(seconds: 10));
    // Premium: migrate cache dir and sweep orphan files in background
    // (non-blocking).
    () async {
      try {
        await migrateCacheIfNeeded(isar);
        await sweepOrphanCacheFiles(isar);
      } catch (e) {
        appLogger.d('migrateCache error: $e');
      }
    }();
    // Sanitize crossfadeSeconds sentinel from old DB (Isar returns -9223372036854775808 for uninitialized int)
    try {
      final s = await isar.appSettingsModels.get(1);
      if (s != null && (s.crossfadeSeconds < 0 || s.crossfadeSeconds > 12)) {
        await isar.writeTxn(() async {
          s.crossfadeSeconds = 0;
          await isar.appSettingsModels.put(s);
        });
        appLogger.d('Sanitized crossfadeSeconds sentinel');
      }
    } catch (e) {
      appLogger.d('crossfade sanitize failed: $e');
    }

    // Create 1x1 transparent PNG for notification largeIcon placeholder (hide white box)
    try {
      final supDir = await getApplicationSupportDirectory();
      final transparentPath = '${supDir.path}/transparent.png';
      final f = File(transparentPath);
      if (!await f.exists() || await f.length() < 10) {
        const b64 =
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';
        await f.writeAsBytes(base64Decode(b64), flush: true);
      }
      AudioPlayerService.transparentArtPath = transparentPath;
      appLogger.d('Transparent art ready: $transparentPath');
    } catch (e) {
      appLogger.d('Transparent art create failed: $e');
    }
  } catch (e) {
    appLogger.d(
        'Isar open failed/timeout: $e — retrying documents dir without timeout (fix hot restart hilang)');
    // Ponytail: jangan fallback ke temp dir (akan bikin DB kosong & history hilang setelah hot restart).
    // Retry sekali lagi dengan documents dir tanpa timeout, baru fallback error UI.
    try {
      final retryDir = await getApplicationDocumentsDirectory();
      isar = await Isar.open(
        [
          TrackModelSchema,
          QueueStateModelSchema,
          QueueItemModelSchema,
          AppSettingsModelSchema,
          LyricsCacheModelSchema,
          PlaylistModelSchema,
          PlaylistTrackModelSchema,
          PlayHistoryModelSchema,
          SearchHistoryModelSchema,
        ],
        directory: retryDir.path,
      );
      appLogger.d('Isar retry open succeeded: ${retryDir.path}');
    } catch (e2) {
      appLogger.d('Retry Isar also failed: $e2');
      runApp(const DatabaseInitErrorApp());
      return;
    }
  }

  // Versioned schema migration: the single entry point for future upgrades.
  try {
    await migrateDatabaseSchema(isar);
  } catch (e) {
    appLogger.d('Database schema migration failed: $e');
    runApp(const DatabaseInitErrorApp());
    return;
  }

  runApp(
    ProviderScope(
      retry: manualRetry,
      overrides: [
        ...playbackSeamOverrides,
        silentLyricsPrefetchOverride,
        appSettingsOverride,
        cacheMaintenanceOverride,
        cacheStatsOverride,
        // Inject Isar instance into repository provider
        isarProvider.overrideWithValue(isar),
        mixHistoryProvider.overrideWith((ref) => readMixHistory(isar)),
        trackRepositoryProvider.overrideWithValue(TrackRepositoryImpl(isar)),
        addToPlaylistLauncherProvider.overrideWithValue(
          showAddToPlaylistSheet,
        ),
      ],
      child: const MainApp(),
    ),
  );
}

/// Themed, localized fallback shown when the local database cannot open.
///
/// The raw error is logged by the caller and never rendered: users get one
/// actionable message instead of a stack trace.
class DatabaseInitErrorApp extends StatelessWidget {
  const DatabaseInitErrorApp({super.key, this.locale});

  /// Optional locale override used by widget tests.
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          final l10n = AppLocalizations.of(context);
          return Scaffold(
            body: SafeArea(
              child: AppStatePanel(
                variant: AppStateVariant.error,
                title: l10n.databaseInitFailedTitle,
                message: l10n.databaseInitFailedMessage,
                code: 'ERR-DB-01',
                footnote: l10n.databaseInitFailedFootnote,
              ),
            ),
          );
        },
      ),
    );
  }
}

class MainApp extends ConsumerStatefulWidget {
  const MainApp({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

class _MainAppState extends ConsumerState<MainApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Restore queue on startup if enabled — fire & forget, never block UI
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        // Gradually refresh legacy downloaded artwork; never blocks startup.
        unawaited(
          ref.read(thumbnailUpgradeServiceProvider).upgradeLegacyThumbnails(),
        );
        final isar = ref.read(isarProvider);
        final settings = await isar.appSettingsModels
            .get(1)
            .timeout(const Duration(seconds: 2));
        if (settings?.resumeOnStartup ?? true) {
          // Don't await — let it run in background, catch errors
          ref
              .read(playerControllerProvider.notifier)
              .restoreQueueState()
              .catchError((e) {
            appLogger.d('restoreQueueState failed (non-fatal): $e');
          }).timeout(const Duration(seconds: 8), onTimeout: () {
            appLogger.d('restoreQueueState timeout (non-fatal)');
          });
        }
      } catch (e) {
        appLogger.d('Settings load failed (non-fatal): $e');
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      ref.read(playerControllerProvider.notifier).saveQueueState();
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    // Re-resolve the system locale fallback while the app is running.
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final goRouter = ref.watch(appRouterProvider);
    final hasTrack = ref.watch(
      playerControllerProvider.select((state) => state.currentTrack != null),
    );

    return VoidzApp(
      routerConfig: goRouter,
      miniPlayer: hasTrack ? const MiniPlayer() : null,
    );
  }
}

/// Root `MaterialApp` whose theme follows [themeModeProvider] and whose
/// locale follows the persisted [AppLanguageMode].
class VoidzApp extends ConsumerWidget {
  const VoidzApp({
    super.key,
    required this.routerConfig,
    this.miniPlayer,
  });

  final GoRouter routerConfig;

  /// Chrome injection point: the composition root owns the mini-player
  /// instance so `shared/` never imports a feature widget.
  final Widget? miniPlayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider).value;
    final languageMode = settings?.appLanguageMode ?? AppLanguageMode.system;

    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      locale: resolveAppLocale(
        languageMode,
        platformLocales: WidgetsBinding.instance.platformDispatcher.locales,
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: routerConfig,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        return AppChrome(
          router: routerConfig,
          miniPlayer: miniPlayer,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
