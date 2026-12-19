import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/providers/connectivity_provider.dart';
import 'package:my_music_player/features/cache/data/datasources/cache_download_service.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/features/player/data/datasources/audio_player_service.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';
import 'package:my_music_player/features/player/presentation/providers/player_controller.dart';
import 'package:my_music_player/features/player/presentation/widgets/mini_player.dart';
import 'package:my_music_player/features/settings/data/models/app_settings_model.dart';
import 'package:my_music_player/features/settings/presentation/providers/settings_provider.dart';
import 'package:my_music_player/l10n/app_localizations.dart';
import 'package:path_provider/path_provider.dart';

import '../test/features/player/presentation/providers/fakes.dart';

/// Device playback suite for the real `just_audio` engine.
///
/// Run on a device with:
/// `flutter test integration_test/playback_test.dart -d <deviceId>`
///
/// Prerequisites:
/// - notification permission granted to the app before the run, otherwise the
///   Android 13+ system dialog blocks the first play:
///   `adb shell pm grant io.github.nazrulfajar.voidzmusic android.permission.POST_NOTIFICATIONS`
/// - the device must not be in silent mode if the check actually listens.
///
/// A true process restart cannot be performed from inside one integration
/// test run, so the restore case recreates the controller and container over
/// the same persisted queue repository, which exercises the same restore path
/// as a cold start. The background/notification case stays manual.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File toneFile;

  setUpAll(() async {
    tempDir = await getTemporaryDirectory();
    toneFile = File('${tempDir.path}/voidz-integration-tone.wav');
    await toneFile.writeAsBytes(_wavTone(seconds: 4), flush: true);
  });

  tearDownAll(() async {
    if (await toneFile.exists()) {
      await toneFile.delete();
    }
  });

  Track localTrack(String id, String title) {
    return Track(
      sourceId: id,
      title: title,
      artist: 'Integration',
      durationMs: 4000,
      source: TrackSource.local,
      isCached: true,
      localAudioPath: toneFile.path,
    );
  }

  late FakeTrackRepository trackRepo;
  late FakeQueueRepository queueRepo;
  late FakePlaylistRepository playlistRepo;
  late FakeCacheDownloadService cacheService;
  late ProviderContainer container;
  late PlayerController controller;

  ProviderContainer createContainer() {
    return ProviderContainer(
      overrides: [
        apiServiceProvider.overrideWithValue(FakeApiService()),
        trackRepositoryProvider.overrideWithValue(trackRepo),
        cacheDownloadServiceProvider.overrideWithValue(cacheService),
        queueRepositoryProvider.overrideWithValue(queueRepo),
        playlistRepositoryProvider.overrideWithValue(playlistRepo),
        connectivityProvider.overrideWith((ref) => Stream<bool>.value(true)),
        appSettingsProvider.overrideWith(
          (ref) => Stream.value(AppSettingsModel()),
        ),
      ],
    );
  }

  setUp(() {
    trackRepo = FakeTrackRepository();
    queueRepo = FakeQueueRepository();
    playlistRepo = FakePlaylistRepository();
    cacheService = FakeCacheDownloadService();
    container = createContainer();
    controller = container.read(playerControllerProvider.notifier);
  });

  tearDown(() {
    container.dispose();
  });

  testWidgets('plays, pauses, skips next and previous, and shows mini player',
      (tester) async {
    final first = localTrack('it-1', 'Integration One');
    final second = localTrack('it-2', 'Integration Two');

    // just_audio can complete play() only after playback stops or pauses.
    final playing = controller.playTrack(first, queue: [first, second]);
    await _waitFor(
      () =>
          controller.state.currentTrack?.sourceId == 'it-1' &&
          controller.state.isPlaying,
      reason: 'first track should start playing',
    );

    await controller.pause();
    await playing.timeout(const Duration(seconds: 20));
    await _waitFor(() => !controller.state.isPlaying,
        reason: 'pause should stop the playing flag');

    unawaited(controller.play());
    await _waitFor(() => controller.state.isPlaying,
        reason: 'play should resume');

    unawaited(controller.playNext());
    await _waitFor(() => controller.state.currentTrack?.sourceId == 'it-2',
        reason: 'next should move the queue forward');

    await controller.seek(Duration.zero);
    unawaited(controller.playPrevious());
    await _waitFor(() => controller.state.currentTrack?.sourceId == 'it-1',
        reason: 'previous within 3s should move the queue back');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            bottomNavigationBar: MiniPlayer(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Integration One'), findsWidgets);
  });

  testWidgets('restores the queue when the owning controller is recreated',
      (tester) async {
    final first = localTrack('it-1', 'Integration One');
    final second = localTrack('it-2', 'Integration Two');
    trackRepo.tracks[first.sourceId] = first;
    trackRepo.tracks[second.sourceId] = second;

    // just_audio can complete play() only after playback stops or pauses.
    final playing = controller.playTrack(first, queue: [first, second]);
    await _waitFor(() => controller.state.isPlaying,
        reason: 'playback should start before saving');
    await controller.seek(const Duration(milliseconds: 750));
    await _waitFor(
      () =>
          container
              .read(audioPlayerServiceProvider)
              .player
              .position
              .inMilliseconds >=
          700,
      reason: 'engine should report the seeked position',
    );
    await controller.saveQueueState();
    await controller.pause();
    await playing.timeout(const Duration(seconds: 20));

    container.dispose();
    container = createContainer();
    controller = container.read(playerControllerProvider.notifier);

    await controller.restoreQueueState();
    await _waitFor(() => controller.state.currentTrack?.sourceId == 'it-1',
        reason: 'restore should bring back the current track');
    expect(
      controller.state.currentQueue.map((track) => track.sourceId),
      containsAll(['it-1', 'it-2']),
    );
  });
}

/// Polls an observable condition with real time between frames.
///
/// Integration tests run under the live binding, so timers are real; waiting
/// for engine/queue state is never a fixed sleep.
Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail(reason ?? 'condition not reached within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// A short mono 16-bit PCM WAV tone, so playback needs no network or asset.
Uint8List _wavTone({required int seconds, int sampleRate = 22050}) {
  final sampleCount = sampleRate * seconds;
  final dataSize = sampleCount * 2;
  final bytes = BytesBuilder();
  void ascii(String value) => bytes.add(value.codeUnits);
  void u16(int value) => bytes.add([value & 0xff, (value >> 8) & 0xff]);
  void u32(int value) => bytes.add([
        value & 0xff,
        (value >> 8) & 0xff,
        (value >> 16) & 0xff,
        (value >> 24) & 0xff,
      ]);

  ascii('RIFF');
  u32(36 + dataSize);
  ascii('WAVE');
  ascii('fmt ');
  u32(16);
  u16(1); // PCM
  u16(1); // mono
  u32(sampleRate);
  u32(sampleRate * 2); // byte rate
  u16(2); // block align
  u16(16); // bits per sample
  ascii('data');
  u32(dataSize);
  for (var i = 0; i < sampleCount; i++) {
    final sample =
        (8000 * math.sin(2 * math.pi * 440 * i / sampleRate)).round();
    u16(sample & 0xffff);
  }
  return bytes.toBytes();
}
