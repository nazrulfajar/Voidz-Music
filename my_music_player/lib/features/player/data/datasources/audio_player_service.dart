import 'dart:async';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import '../../../../core/network/local_proxy_server.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../domain/audio/playback_engine.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/atomic_file_download.dart';
import '../../../../core/utils/cache_dir_helper.dart';
import 'volume_fade_controller.dart';

// Compatibility re-export for importers that wave A may not touch
// (blocked by files owned by another session); remove in wave B.
export '../../di/player_providers.dart' show audioPlayerServiceProvider;

class AudioPlayerService implements PlaybackEngine {
  // Transparent 1x1 PNG to hide white largeIcon box (Infinix MediaStyle placeholder)
  static String? transparentArtPath;
  final AudioPlayer _player;
  ConcatenatingAudioSource? _playlist;
  AudioSession? _session;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _becomingNoisySub;
  bool _wasPlayingBeforeInterruption = false;
  double _volumeBeforeDuck = 1.0;

  /// Callback to check if audio focus handling is enabled (from AppSettings)
  bool Function()? _audioFocusEnabledCheck;

  // Ponytail: buffer kecil untuk local file agar seek/play instant & tidak lag; network tetap lancar
  AudioPlayerService()
      : _player = AudioPlayer(
          audioLoadConfiguration: const AudioLoadConfiguration(
            androidLoadControl: AndroidLoadControl(
              minBufferDuration: Duration(seconds: 8),
              maxBufferDuration: Duration(seconds: 20),
              backBufferDuration: Duration(seconds: 3),
            ),
            darwinLoadControl: DarwinLoadControl(
              preferredForwardBufferDuration: Duration(seconds: 8),
            ),
          ),
        );

  AudioPlayer get player => _player;

  Stream<int?> get currentIndexStream => _player.currentIndexStream;

  /// Emits whenever playback reaches the end of the current track.
  /// Narrow completion seam for the sleep timer; presentation must not
  /// reach through [player] to observe processing state.
  @override
  Stream<void> get playbackCompletedStream => _player.playerStateStream
      .where((state) => state.processingState == ProcessingState.completed)
      .map((_) {});
  // PlaybackEngine seam: semantic delegations so presentation never
  // needs the raw player. Each forwards the exact just_audio member.
  @override
  Duration get position => _player.position;

  @override
  int? get currentIndex => _player.currentIndex;

  @override
  bool get hasNext => _player.hasNext;

  @override
  bool get hasPrevious => _player.hasPrevious;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _player.playbackEventStream;

  @override
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;

  @override
  Stream<SequenceState?> get sequenceStateStream => _player.sequenceStateStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Future<void> seekToNext() => _player.seekToNext();

  @override
  Future<void> seekToPrevious() => _player.seekToPrevious();

  @override
  Future<Duration?> setAudioSource(AudioSource source) =>
      _player.setAudioSource(source);

  @override
  void setAudioFocusCheck(bool Function() check) {
    _audioFocusEnabledCheck = check;
  }

  @override
  Future<void> init() async {
    try {
      _session = await AudioSession.instance;
      await _session!.configure(const AudioSessionConfiguration.music());

      _interruptionSub = _session!.interruptionEventStream.listen((event) {
        final enabled = _audioFocusEnabledCheck?.call() ?? true;
        if (!enabled) return;
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _volumeBeforeDuck = _player.volume;
              _player.setVolume(_volumeBeforeDuck * 0.5);
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              _wasPlayingBeforeInterruption = _player.playing;
              _player.pause();
              break;
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume(_volumeBeforeDuck);
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              if (_wasPlayingBeforeInterruption) {
                _player.play();
              }
              break;
          }
        }
      });

      _becomingNoisySub = _session!.becomingNoisyEventStream.listen((_) {
        // Always pause on headset unplug to avoid speaker leak
        _player.pause();
      });

      // Activate session
      await _session!.setActive(true);
    } catch (e) {
      appLogger.d('AudioSession init failed: $e');
    }
  }

  @override
  Future<void> startPlaylist(List<AudioSource> sources,
      {int initialIndex = 0}) async {
    try {
      _playlist = ConcatenatingAudioSource(
        children: sources,
        useLazyPreparation: true,
        shuffleOrder: DefaultShuffleOrder(),
      );
      await _player.setAudioSource(_playlist!,
          initialIndex: initialIndex, preload: true);
    } catch (e) {
      appLogger.d("Error setting audio source: $e");
      rethrow;
    }
  }

  Future<void> appendToPlaylist(AudioSource source) async {
    if (_playlist != null) {
      await _playlist!.add(source);
    }
  }

  /// Window-audio port: the sequence the upcoming window reads.
  @override
  int get sequenceLength => _player.sequence?.length ?? 0;

  @override
  int get sequenceIndex => _player.currentIndex ?? 0;

  /// Creates the source for an already-resolved track with the original
  /// local/stream + headers choice, then appends it to the sequence.
  @override
  Future<void> appendResolvedTrack(
    Track track, {
    Map<String, String>? headers,
  }) async {
    final isLocal = track.isCached && track.localAudioPath != null;
    final uri = isLocal ? track.localAudioPath! : track.streamUrl!;
    final source = createAudioSourceFromTrack(
      uri,
      track,
      headers: headers,
      isLocal: isLocal,
    );
    await appendToPlaylist(source);
  }

  @override
  Future<void> clearUpcoming() async {
    if (_playlist != null && _player.currentIndex != null) {
      final nextIdx = _player.currentIndex! + 1;
      if (nextIdx < _playlist!.length) {
        await _playlist!.removeRange(nextIdx, _playlist!.length);
      }
    }
  }

  @override
  Future<void> moveInPlaylist(int oldIndex, int newIndex) async {
    if (_playlist != null) {
      await _playlist!.move(oldIndex, newIndex);
    }
  }

  @override
  Future<void> removeFromPlaylist(int index) async {
    if (_playlist != null && index >= 0 && index < _playlist!.length) {
      await _playlist!.removeAt(index);
    }
  }

  /// Premium: resolve artUri — ponytail tanpa File.existsSync di main thread (lag local).
  /// Prioritas: local file → remote https → transparent. Untuk local, langsung Uri.file tanpa stat.
  Uri? _resolveArtUri({String? localPath, String? remoteUrl}) {
    // 1. Local file cached — langsung file, tidak stat (Image/FileImage akan handle miss via errorBuilder)
    if (localPath != null && localPath.isNotEmpty) {
      try {
        if (localPath.startsWith('/')) {
          return Uri.file(localPath);
        }
        if (localPath.startsWith('http://') ||
            localPath.startsWith('https://')) {
          return Uri.parse(localPath);
        }
      } catch (e) {
        appLogger.d('Ignored invalid local artwork path: $e');
      }
    }
    // 2. Remote thumbnail_url
    if (remoteUrl != null && remoteUrl.isNotEmpty) {
      final t = remoteUrl.trim();
      if (t.startsWith('http://') || t.startsWith('https://')) {
        try {
          return Uri.parse(t);
        } catch (e) {
          appLogger.d('Ignored invalid artwork URL: $e');
        }
      } else if (t.startsWith('/')) {
        // Tanpa stat — langsung file
        try {
          return Uri.file(t);
        } catch (e) {
          appLogger.d('Ignored invalid artwork file path: $e');
        }
      }
    }
    // 3. Fallback transparan 1x1 hanya jika benar-benar tidak ada art
    if (transparentArtPath != null) {
      try {
        return Uri.file(transparentArtPath!);
      } catch (e) {
        appLogger.d('Ignored invalid transparent artwork path: $e');
      }
    }
    return null;
  }

  static const int _minimumThumbnailBytes = 1000;
  static final Set<String> _thumbnailWritesInFlight = {};

  /// Async cache thumb remote ke file lokal untuk next playback offline.
  ///
  /// Writes to `.part` and only renames a validated download, closes its Dio
  /// after use, and never lets two writers share the same path. Fire & forget.
  void _ensureThumbCached(String sourceId, String remoteUrl) {
    Future.microtask(() async {
      Dio? dio;
      try {
        final cacheDir = await getCacheDir();
        final thumbName = buildThumbFileName(sourceId, remoteUrl);
        final thumbPath = '${cacheDir.path}/$thumbName';
        final existing = File(thumbPath);
        if (await existing.exists() &&
            await existing.length() > _minimumThumbnailBytes) {
          return;
        }
        if (!_thumbnailWritesInFlight.add(thumbPath)) return;
        try {
          dio = Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15)));
          final client = dio;
          await downloadFileAtomically(
            url: remoteUrl,
            targetPath: thumbPath,
            download: (url, path) => client.download(url, path),
            verify: (partial) async =>
                await partial.exists() &&
                await partial.length() > _minimumThumbnailBytes,
          );
        } finally {
          _thumbnailWritesInFlight.remove(thumbPath);
        }
      } catch (e) {
        // Artwork caching is best effort.
        appLogger.d('Thumbnail cache failed for $sourceId: $e');
      } finally {
        dio?.close(force: true);
      }
    });
  }

  @override
  AudioSource createAudioSourceFromTrack(String url, dynamic track,
      {Map<String, String>? headers, bool isLocal = false}) {
    final String id = track.sourceId as String;
    final String title = track.title as String;
    final String? artist = track.artist as String?;
    final String? album = track.album as String?;
    final int durationMs = (track.durationMs as int?) ?? 0;
    final String? localThumb = track.localThumbnailPath as String?;
    final String? remoteThumb = track.thumbnailUrl as String?;
    Uri? art = _resolveArtUri(localPath: localThumb, remoteUrl: remoteThumb);
    // Jika masih remote dan belum ada file lokal, trigger background cache — tanpa existsSync blok
    if (remoteThumb != null && remoteThumb.isNotEmpty) {
      final needsCache = localThumb == null || localThumb.isEmpty;
      if (needsCache && art != null && art.scheme.startsWith('http')) {
        _ensureThumbCached(id, remoteThumb);
      }
    }
    final mediaItem = MediaItem(
      id: id,
      title: title,
      artist: artist ?? 'Unknown',
      album: album,
      duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
      artUri: art,
    );
    if (isLocal) {
      return AudioSource.file(url, tag: mediaItem);
    } else {
      final proxiedUrl =
          LocalProxyServer.instance.addUrl(url, headers: headers, ownerId: id);
      return AudioSource.uri(Uri.parse(proxiedUrl), tag: mediaItem);
    }
  }

  AudioSource createAudioSource(String url,
      {required String id,
      required String title,
      String? artist,
      String? album,
      String? artUri,
      Duration? duration,
      Map<String, String>? headers,
      bool isLocal = false}) {
    Uri? art;
    // artUri param bisa berupa local path atau remote https — pakai resolver sama
    if (artUri != null && artUri.isNotEmpty) {
      final t = artUri.trim();
      if (t.startsWith('http://') || t.startsWith('https://')) {
        try {
          art = Uri.parse(t);
        } catch (e) {
          appLogger.d('Ignored invalid artwork URL for $id: $e');
        }
        _ensureThumbCached(id, t);
      } else if (t.startsWith('/')) {
        art = _resolveArtUri(localPath: t, remoteUrl: null);
      } else {
        art = _resolveArtUri(localPath: null, remoteUrl: t);
      }
    }
    art ??= _resolveArtUri(localPath: null, remoteUrl: null);
    final mediaItem = MediaItem(
      id: id,
      title: title,
      artist: artist ?? 'Unknown',
      album: album,
      duration: duration,
      artUri: art,
    );

    if (isLocal) {
      return AudioSource.file(
        url,
        tag: mediaItem,
      );
    } else {
      // Use our LocalProxyServer to fetch the stream, bypassing ExoPlayer's HTTP limitations!
      final proxiedUrl =
          LocalProxyServer.instance.addUrl(url, headers: headers, ownerId: id);

      return AudioSource.uri(
        Uri.parse(proxiedUrl),
        tag: mediaItem,
      );
    }
  }

  @override
  Future<void> play() async => await _player.play();

  @override
  Future<void> pause() async {
    // A pause in the middle of a fade must not leave a half-faded volume.
    await _fades.abortAndRestore();
    await _player.pause();
  }

  /// Raw pause used by the sleep timer. Unlike [pause], it does not abort
  /// an in-progress crossfade, preserving the timer's established behavior.
  /// Other callers keep using [pause].
  @override
  Future<void> pauseForSleepTimer() => _player.pause();

  @override
  Future<void> stop() async => await _player.stop();

  @override
  Future<void> seek(Duration position) async => await _player.seek(position);

  @override
  Future<void> setRepeatMode(LoopMode mode) async =>
      await _player.setLoopMode(mode);

  Future<void> setShuffleModeEnabled(bool enabled) async =>
      await _player.setShuffleModeEnabled(enabled);

  Future<void> setVolume(double volume) async =>
      await _player.setVolume(volume);

  // Cancelable fade owner shared by manual and auto crossfades.
  late final VolumeFadeController _fades = VolumeFadeController(
    setVolume: (volume) => _player.setVolume(volume),
    isPlaying: () => _player.playing,
  );

  Future<void> _fadeVolume(
      {required double from,
      required double to,
      required int steps,
      required int stepMs}) {
    return _fades.fade(from: from, to: to, steps: steps, stepMs: stepMs);
  }

  /// Premium crossfade: cancelable, no silence gap, single volume timeline
  @override
  Future<void> crossfadeToNext(int seconds) async {
    if (seconds <= 0) {
      if (_player.hasNext) await _player.seekToNext();
      return;
    }
    const steps = 20;
    final half = seconds / 2;
    final stepMs = (half * 1000 / steps).round().clamp(30, 400);
    // Fade out
    await _fadeVolume(
        from: _player.volume, to: 0.0, steps: steps, stepMs: stepMs);
    if (_player.hasNext) {
      await _player.seekToNext();
    } else {
      await _player.seek(Duration.zero);
    }
    await _fades.wait(const Duration(milliseconds: 60));
    // Fade in
    await _fadeVolume(from: 0.0, to: 1.0, steps: steps, stepMs: stepMs);
  }

  @override
  Future<void> crossfadeToPrevious(int seconds) async {
    if (seconds <= 0) {
      if (_player.hasPrevious) await _player.seekToPrevious();
      return;
    }
    const steps = 20;
    final half = seconds / 2;
    final stepMs = (half * 1000 / steps).round().clamp(30, 400);
    await _fadeVolume(
        from: _player.volume, to: 0.0, steps: steps, stepMs: stepMs);
    if (_player.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
    } else if (_player.hasPrevious) {
      await _player.seekToPrevious();
    }
    await _fadeVolume(from: 0.0, to: 1.0, steps: steps, stepMs: stepMs);
  }

  /// Auto crossfade when position nears end; a manual crossfade cancels it
  /// through the shared fade controller.
  StreamSubscription<Duration>? _autoCrossfadeSub;
  StreamSubscription<Duration?>? _durationSub;
  bool _autoFadeActive = false;
  @override
  void enableAutoCrossfade(int Function() crossfadeSecondsProvider) {
    _autoCrossfadeSub?.cancel();
    _durationSub?.cancel();
    Duration? lastDuration;
    _durationSub = _player.durationStream.listen((d) => lastDuration = d);
    _autoCrossfadeSub = _player.positionStream.listen((pos) async {
      if (_autoFadeActive) return;
      final dur = lastDuration ?? _player.duration;
      if (dur == null) return;
      final seconds = crossfadeSecondsProvider();
      if (seconds <= 0) return;
      final remaining = dur - pos;
      if (remaining.inMilliseconds > 0 &&
          remaining.inMilliseconds <= seconds * 1000 &&
          remaining.inMilliseconds > (seconds * 1000 - 600) &&
          _player.playing &&
          _player.hasNext) {
        _autoFadeActive = true;
        try {
          const steps = 12;
          final stepMs =
              (remaining.inMilliseconds / steps).round().clamp(40, 500);
          await _fades.fade(
              from: _player.volume, to: 0.0, steps: steps, stepMs: stepMs);
          if (_fades.isDisposed || !_player.playing) return;
          await _fades.wait(Duration(milliseconds: (seconds * 500).round()));
          if (_fades.isDisposed || !_player.playing) return;
          await _fades.fade(from: 0.0, to: 1.0, steps: steps, stepMs: stepMs);
        } finally {
          _autoFadeActive = false;
        }
      }
    });
  }

  void dispose() {
    _interruptionSub?.cancel();
    _becomingNoisySub?.cancel();
    _autoCrossfadeSub?.cancel();
    _durationSub?.cancel();
    _fades.dispose();
    _session?.setActive(false);
    _player.dispose();
  }
}
