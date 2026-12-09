import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../../core/network/local_proxy_server.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:logger/logger.dart';
import '../../data/datasources/audio_player_service.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../di/player_providers.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../domain/queue/play_queue.dart';

import '../../../../core/network/api_service.dart';
import '../../domain/repositories/track_repository.dart';

import '../../../cache/data/datasources/cache_download_service.dart';
import '../../data/mappers/queue_snapshot_mapper.dart';
import '../../../cache/domain/cache_policy.dart';
import '../../../../core/constants/enums.dart';
import '../../../../core/providers/connectivity_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../library/presentation/providers/playlist_provider.dart';
import '../../../library/presentation/providers/playlist_detail_provider.dart';
import '../../../library/di/library_providers.dart';
import '../../../home/presentation/providers/home_provider.dart';
import 'sleep_timer_provider.dart';

final playerControllerProvider =
    StateNotifierProvider<PlayerController, PlayerState>((ref) {
  final audioService = ref.read(audioPlayerServiceProvider);
  final apiService = ref.read(apiServiceProvider);
  final trackRepo = ref.read(trackRepositoryProvider);
  final cacheDownloadService = ref.read(cacheDownloadServiceProvider);
  return PlayerController(
      audioService, apiService, trackRepo, cacheDownloadService, ref);
});

class PlayerState {
  final Track? currentTrack;
  final List<Track> currentQueue;
  final int currentIndex;
  final bool isPlaying;

  /// Snapshot of the engine position at the last state change.
  ///
  /// Live progress comes from `playerPositionProvider` / `playerProgressProvider`;
  /// this value only seeds progress widgets before the engine streams its
  /// first tick (for example a restored queue that is still paused). It is
  /// never updated by the 200 ms position stream.
  final Duration position;

  /// Snapshot of the media duration, see [position].
  final Duration duration;
  final LoopMode loopMode;
  final bool isShuffleEnabled;
  final String? errorMessage;

  PlayerState({
    this.currentTrack,
    this.currentQueue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.loopMode = LoopMode.off,
    this.isShuffleEnabled = false,
    this.errorMessage,
  });

  PlayerState copyWith({
    Track? currentTrack,
    List<Track>? currentQueue,
    int? currentIndex,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    LoopMode? loopMode,
    bool? isShuffleEnabled,
    String? errorMessage,
  }) {
    return PlayerState(
      currentTrack: currentTrack ?? this.currentTrack,
      currentQueue: currentQueue ?? this.currentQueue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      loopMode: loopMode ?? this.loopMode,
      isShuffleEnabled: isShuffleEnabled ?? this.isShuffleEnabled,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  PlayerState clearError() {
    return PlayerState(
      currentTrack: currentTrack,
      currentQueue: currentQueue,
      currentIndex: currentIndex,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      loopMode: loopMode,
      isShuffleEnabled: isShuffleEnabled,
      errorMessage: null,
    );
  }
}

class PlayerController extends StateNotifier<PlayerState> {
  final AudioPlayerService _audioService;
  final ApiService _apiService;
  final TrackRepository _trackRepo;
  final CacheDownloadService _cacheDownloadService;
  final Ref _ref;

  PlayQueue _queue = PlayQueue();
  int _windowStartQueueIndex = 0;
  bool _isResolvingNext = false;
  bool _isFetchingUpNext = false;
  int _queueSessionId = 0;
  final Map<String, Map<String, String>> _trackHeaders = {};
  final Logger _log = Logger();
  Timer? _saveDebounce;
  final List<StreamSubscription> _subscriptions = [];
  int _consecutiveResolveFailures = 0;
  String? _last403TrackId;
  DateTime? _last403RestartAt;

  /// Set once the provider/container owning this controller is disposed.
  ///
  /// Async work that outlives the controller (resolve-next, auto-fetch,
  /// cache targets, history) must stop touching `_ref` or `state` after it.
  bool _disposed = false;

  /// Starts a new playback session.
  ///
  /// Every async operation that can change the queue or the audio takes the
  /// returned token and drops its result once the token is no longer current.
  /// Flags and failure counters reset together with the session change.
  int _beginSession() {
    _queueSessionId++;
    _isResolvingNext = false;
    _isFetchingUpNext = false;
    _consecutiveResolveFailures = 0;
    return _queueSessionId;
  }

  bool _isCurrentSession(int sessionId) => sessionId == _queueSessionId;

  /// A session is stale when a newer session started or the controller was
  /// disposed; late async results must be dropped in both cases.
  bool _isStale(int sessionId) => _disposed || !_isCurrentSession(sessionId);

  PlayerController(this._audioService, this._apiService, this._trackRepo,
      this._cacheDownloadService, this._ref)
      : super(PlayerState()) {
    _initStreams();
    // Wire audio focus check to AudioPlayerService
    _audioService.setAudioFocusCheck(() {
      final settings = _ref.read(appSettingsProvider).value;
      return settings?.audioFocusPause ?? true;
    });
    // Init audio session (fire and forget)
    _audioService.init();
    // Enable auto crossfade for gapless queue (reads live setting)
    _audioService.enableAutoCrossfade(() {
      final s = _ref.read(appSettingsProvider).value;
      return s?.crossfadeSeconds.clamp(0, 12) ?? 0;
    });
    // Wire proxy 403 re-resolve. The proxy hands over the stable owner id
    // (track source id), never a guessed URL match.
    LocalProxyServer.instance.onResolveExpired = (ownerId, expiredUrl) async {
      try {
        final idx = _queue.indexOfSourceId(ownerId);
        final owner = idx == -1 ? null : _queue.trackAt(idx);
        if (owner == null) return null;
        final settings = _ref.read(appSettingsProvider).value;
        final quality = settings?.preferredAudioQuality.name ?? 'medium';
        final data = await _apiService.resolve(owner.sourceId,
            source: owner.source.name, quality: quality);
        final newUrl = data['stream_url'] as String?;
        if (newUrl == null || newUrl.isEmpty) return null;
        final rawHeaders = data['headers'];
        final Map<String, String>? headers = rawHeaders?.map<String, String>(
            (k, v) => MapEntry(k.toString(), v.toString()));
        if (headers != null) _trackHeaders[owner.sourceId] = headers;
        final current = _queue.trackAt(idx);
        if (current != null) {
          _queue.replaceAt(
            idx,
            current.copyWith(
              streamUrl: newUrl,
              streamUrlExpiresAt: DateTime.tryParse(data['expires_at'] ?? ''),
            ),
          );
          _syncQueueState();
        }
        return ProxyResolvedSource(newUrl, headers: headers);
      } catch (e) {
        _log.d('Proxy re-resolve failed: $e');
        return null;
      }
    };
    _ref.listen(appSettingsProvider, (previous, next) {
      if (previous?.value?.preferredAudioQuality !=
          next.value?.preferredAudioQuality) {
        _onAudioQualityChanged();
      }
    });
  }

  void _syncQueueState() {
    final currentTrack = _queue.currentTrack;
    if (currentTrack == null) {
      state = PlayerState(
        currentQueue: _queue.tracks,
        currentIndex: _queue.currentIndex,
        isShuffleEnabled: _queue.shuffleEnabled,
        loopMode: _loopModeFromRepeat(_queue.repeatMode),
      );
      return;
    }
    state = state.copyWith(
      currentTrack: currentTrack,
      currentQueue: _queue.tracks,
      currentIndex: _queue.currentIndex,
      isShuffleEnabled: _queue.shuffleEnabled,
      loopMode: _loopModeFromRepeat(_queue.repeatMode),
    );
  }

  void _clearPlayerState() {
    state = PlayerState(
      isPlaying: false,
      currentQueue: const [],
      currentIndex: -1,
      currentTrack: null,
      loopMode: _loopModeFromRepeat(_queue.repeatMode),
      isShuffleEnabled: _queue.shuffleEnabled,
    );
  }

  /// Stops playback and drops the player window while keeping the queue.
  ///
  /// Used when the removed current track had no next entry: the spec says
  /// playback stops, but the remaining queue must survive.
  Future<void> _stopAndKeepQueue() async {
    await _stopPlayerWindow();
    _syncQueueState();
  }

  /// Stops playback, clears the `just_audio` window, and cancels async work.
  Future<void> _stopPlayerWindow() async {
    // Invalidate in-flight work first: a late resolve must not restart audio.
    final sessionId = _beginSession();
    _windowStartQueueIndex = 0;
    try {
      await _audioService.stop();
      if (!_isCurrentSession(sessionId)) return;
      await _audioService.startPlaylist(const []);
    } catch (e) {
      _log.w('Player window reset failed', error: e);
    }
  }

  void _syncWindowAnchor() {
    if (_queue.currentIndex < 0) {
      _windowStartQueueIndex = 0;
      return;
    }
    final playerIndex = _audioService.player.currentIndex ?? 0;
    // Anchor can be negative when the player still holds a previous track that
    // is no longer before current in the queue (e.g. after shuffle ON).
    _windowStartQueueIndex = _queue.currentIndex - playerIndex;
  }

  LoopMode _loopModeFromRepeat(RepeatMode mode) {
    return LoopMode.values.firstWhere(
      (value) => value.name == mode.name,
      orElse: () => LoopMode.off,
    );
  }

  Future<void> _rebuildUpcoming() async {
    try {
      await _audioService.clearUpcoming();
      _beginSession();
      _syncWindowAnchor();
      _resolveAndAppendNextTrack();
    } catch (e) {
      _log.w('Queue window rebuild failed', error: e);
    }
  }

  Future<void> _onAudioQualityChanged() async {
    if (_queue.isEmpty || _queue.currentIndex < 0) return;

    // Clear cached stream URLs from memory for upcoming un-cached tracks
    for (var i = _queue.currentIndex + 1; i < _queue.length; i++) {
      final track = _queue.trackAt(i);
      if (track != null && !track.isCached) {
        _queue.replaceAt(
          i,
          track.copyWith(streamUrl: null, streamUrlExpiresAt: null),
        );
      }
    }
    _syncQueueState();

    // Clear upcoming tracks in just_audio playlist
    await _audioService.clearUpcoming();

    // Re-resolve and append upcoming tracks with new quality
    _beginSession();
    _syncWindowAnchor();
    _resolveAndAppendNextTrack();
  }

  void _initStreams() {
    _subscriptions.add(_audioService.player.playingStream.listen((playing) {
      state = state.copyWith(isPlaying: playing);
    }));

    _subscriptions
        .add(_audioService.player.playerStateStream.listen((playerState) {
      // Premium: LoopOne sudah ditangani just_audio LoopMode.one — jangan restart manual
      // LoopOff completed → biarkan pause, jangan seek0+play (bug sebelumnya)
      if (playerState.processingState == ProcessingState.completed &&
          state.loopMode == LoopMode.one &&
          _audioService.player.position == Duration.zero) {
        _audioService.player.seek(Duration.zero);
        _audioService.player.play();
      }
    }));

    _subscriptions.add(_audioService.player.playbackEventStream
        .listen((event) {}, onError: (Object e, StackTrace stackTrace) {
      _handlePlaybackError(e);
    }));

    _subscriptions.add(_audioService.player.loopModeStream.listen((mode) {
      state = state.copyWith(loopMode: mode);
    }));

    // We manage shuffle manually
    // _audioService.player.shuffleModeEnabledStream.listen((enabled) {
    //   state = state.copyWith(isShuffleEnabled: enabled);
    // });

    _subscriptions.add(
        _audioService.player.sequenceStateStream.listen((sequenceState) async {
      if (sequenceState == null) return;
      final currentSource = sequenceState.currentSource;
      if (currentSource == null) return;

      final tag = currentSource.tag;
      if (tag is MediaItem) {
        final sourceId = tag.id;
        final index = _queue.indexOfSourceId(sourceId);

        if (index != -1 && index != _queue.currentIndex) {
          _log.d(
              'DEBUG: sequenceStateStream - changing index from ${_queue.currentIndex} to $index (sourceId: $sourceId)');
          _queue.select(index);
          final newTrack = _queue.currentTrack;
          if (newTrack != null) {
            _syncQueueState();
            _syncWindowAnchor();

            // Premium konsisten: TrackModel update + PlayHistory log + queue save (survive hot restart)
            // Await agar tidak hilang saat hot restart langsung setelah auto-next
            await _recordPlayHistory(newTrack);
            _scheduleSaveQueue();

            // Resolve next track if needed
            _resolveAndAppendNextTrack();
          }
        }
      }
    }));
  }

  /// Re-resolves an expired stream at most once per track per two minutes.
  ///
  /// The recovery only touches the audio while both the track and the session
  /// that started it are still current; a dismiss, stop, or track change in
  /// the meantime discards the late result.
  Future<void> _handlePlaybackError(Object error) async {
    _log.d('Playback event error: $error');
    final sessionId = _queueSessionId;
    final current = state.currentTrack;
    if (current != null && _isExpiredStreamError(error)) {
      // Allow one recovery per track per two minutes to avoid a restart
      // loop when the fresh URL is still capped or the network is flaky.
      final canRetry = _last403TrackId != current.sourceId ||
          _last403RestartAt == null ||
          DateTime.now().difference(_last403RestartAt!) >
              const Duration(minutes: 2);
      if (canRetry) {
        _last403TrackId = current.sourceId;
        _last403RestartAt = DateTime.now();
        try {
          final fresh = await _resolveTrack(current);
          if (!_isCurrentSession(sessionId)) return;
          if (state.currentTrack?.sourceId != current.sourceId) return;
          if (fresh != null && fresh.streamUrl != null) {
            // Re-create source with fresh URL — premium: full MediaItem
            final isLocal = fresh.isCached && fresh.localAudioPath != null;
            final uri = isLocal ? fresh.localAudioPath! : fresh.streamUrl!;
            final source = _audioService.createAudioSourceFromTrack(uri, fresh,
                headers: _trackHeaders[fresh.sourceId], isLocal: isLocal);
            // Keep queue in sync
            _queue.replaceCurrent(fresh);
            _syncQueueState();
            await _audioService.player.setAudioSource(source);
            if (!_isCurrentSession(sessionId)) return;
            await _audioService.player.play();
            state = state.clearError();
            return;
          }
        } catch (e) {
          _log.d('Session recovery failed: $e');
        }
      }
    }
    if (!_isCurrentSession(sessionId)) return;
    state = state.copyWith(
        errorMessage: 'Network error: Please check your internet connection.');
  }

  bool _isExpiredStreamError(Object error) => error.toString().contains('403');

  void _scheduleSaveQueue() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), () {
      saveQueueState();
    });
  }

  Future<void> _ensureNotificationPermission() async {
    try {
      final status = await Permission.notification.status;
      if (status.isDenied) {
        await Permission.notification.request();
      }
    } catch (e) {
      _log.d('Notification permission request failed: $e');
    }
  }

  // History & RecentlyPlayed konsisten dengan antrean & survive hot restart (ponytail: atomik + handle track baru)
  Future<void> _recordPlayHistory(Track track) async {
    final sourceId = track.sourceId;
    final source = track.source.name;
    // 1. Update playCount/lastPlayedAt — jika track belum di DB (search YT baru), buat dulu
    final updateRes = await _trackRepo.updateTrackPlayCount(sourceId, source);
    // Jika tidak ada model (track baru), save dengan playCount 1
    updateRes.fold((_) {}, (_) {});
    try {
      final check = await _trackRepo.getTrack(sourceId, source);
      final exists = check.fold((_) => false, (t) => t != null);
      if (!exists) {
        await _trackRepo.saveTrack(
            track.copyWith(playCount: 1, lastPlayedAt: DateTime.now()));
        // Coba update lagi untuk increment yang terlewat (first play sudah 1, tidak perlu increment lagi)
      } else {
        // Jika update gagal karena model null sebelumnya (misal save concurrent), pastikan lastPlayedAt sudah ter-set
        // updateTrackPlayCount sudah handle increment; jika track baru tadi sudah di-save, playCount sudah 1
      }
    } catch (e) {
      _log.d('Play history track sync failed: $e');
    }
    if (_disposed) return;
    // 2. PlayHistory (10000 limit) — untuk yearly Recap
    try {
      final plRepo = _ref.read(playlistRepositoryProvider);
      (await plRepo.addToPlayHistory(sourceId)).orThrow();
    } catch (e) {
      _log.d('Play history save failed: $e');
    }
    if (_disposed) return;
    // 3. Invalidate semua consumer history/recently — konsisten antrean ↔ UI
    _ref.invalidate(allPlaylistsProvider);
    _ref.invalidate(playlistTracksProvider);
    _ref.invalidate(recentlyPlayedProvider);
    _ref.invalidate(quickPicksProvider);
  }

  @override
  void dispose() {
    _disposed = true;
    _saveDebounce?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
    LocalProxyServer.instance.onResolveExpired = null;
    super.dispose();
  }

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    final sessionId = _beginSession();
    await _ensureNotificationPermission();
    if (!_isCurrentSession(sessionId)) return;
    state = state.clearError();

    final resolvedTrack = await _resolveTrack(track);
    if (!_isCurrentSession(sessionId)) return;
    if (resolvedTrack == null) {
      state = state.copyWith(
          errorMessage:
              'Failed to resolve "${track.title}". Please check your connection.');
      // The selection failed: stop the old audio instead of leaving it
      // playing behind a track that never loaded.
      await _stopPlayerWindow();
      return;
    }

    // Commit the selection only after it resolved, so a failed play never
    // shows up as the current track.
    _queue.start(track, queue: queue);
    _queue.replaceCurrent(resolvedTrack);
    _syncQueueState();

    final isLocal =
        resolvedTrack.isCached && resolvedTrack.localAudioPath != null;
    final uri =
        isLocal ? resolvedTrack.localAudioPath! : resolvedTrack.streamUrl!;

    final source = _audioService.createAudioSourceFromTrack(uri, resolvedTrack,
        headers: _trackHeaders[resolvedTrack.sourceId], isLocal: isLocal);

    try {
      await _audioService.startPlaylist([source]);
      if (!_isCurrentSession(sessionId)) return;
      _windowStartQueueIndex = _queue.currentIndex;
      await _audioService.play();
    } catch (e) {
      if (!_isCurrentSession(sessionId)) return;
      _log.d('Failed to play track: $e');
      state = state.copyWith(
          errorMessage:
              'Network error: Failed to stream track. Please check connection.');
      return;
    }

    if (!_isCurrentSession(sessionId)) return;
    // Trigger background cache download targets
    _updateCacheTargets();

    await _recordPlayHistory(resolvedTrack);

    _resolveAndAppendNextTrack();
    _scheduleSaveQueue();
  }

  Future<void> _updateCacheTargets() async {
    if (_disposed) return;
    final settings = _ref.read(appSettingsProvider).value;
    final policy = _ref.read(cachePolicyProvider);
    // Single guard via CachePolicy — cache_download_service tidak lagi cek wifi
    if (settings != null) {
      List<ConnectivityResult> results;
      try {
        results = (await Connectivity().checkConnectivity()).toList();
      } catch (_) {
        // A failing connectivity plugin must not break background caching.
        results = const [];
      }
      if (_disposed) return;
      // policy expects List<ConnectivityResult> or single
      final allow = policy.shouldAllowDownloadFromResults(
        autoCacheEnabled: settings.autoCacheEnabled,
        wifiOnly: settings.wifiOnlyDownload,
        results: results,
      );
      if (!allow) return;
    }

    final candidates = <Track>[];

    // Keep previous track if it was being downloaded (don't cancel mid-download)
    if (_queue.currentIndex > 0) {
      final prev = _queue.trackAt(_queue.currentIndex - 1);
      if (prev != null &&
          prev.streamUrl != null &&
          !prev.isCached &&
          _cacheDownloadService.isDownloading(prev.sourceId)) {
        candidates.add(prev);
      }
    }

    final current = _queue.currentTrack;
    if (current != null &&
        _queue.currentIndex >= 0 &&
        _queue.currentIndex < _queue.length) {
      if (current.streamUrl != null && !current.isCached) {
        candidates.add(current);
      }
    }

    for (int i = 1; i <= 4; i++) {
      if (_queue.currentIndex + i < _queue.length) {
        final t = _queue.trackAt(_queue.currentIndex + i);
        if (t != null && t.streamUrl != null && !t.isCached) {
          candidates.add(t);
        }
      }
    }

    // Dedup + policy skip (high-quality preserve) — single DB hit via batch
    final seen = <String>{};
    final deduped = candidates.where((t) => seen.add(t.sourceId)).toList();
    if (deduped.isEmpty) {
      _cacheDownloadService.setTargetTracks([]);
      return;
    }
    final ids = deduped.map((t) => t.sourceId).toList();
    final existingTracks =
        (await _trackRepo.getTracksBySourceIds(ids)).orThrow();
    if (_disposed) return;
    final existingMap = {for (final t in existingTracks) t.sourceId: t};

    final targets = <Track>[];
    final pref = settings?.preferredAudioQuality.name ?? 'medium';
    for (final t in deduped) {
      final db = existingMap[t.sourceId];
      if (db != null && db.isCached) {
        // Policy: never overwrite a cached copy that is already better.
        if (policy.shouldSkipDueToHigherQuality(
            cachedQuality: db.cachedQuality, prefQuality: pref)) {
          continue;
        }
        // Upgrade only when the in-memory track already carries a stream at
        // the preferred quality; otherwise the old URL would be stored under
        // the new quality label.
        final canUpgrade = policy.shouldUpgradeCache(
              cachedQuality: db.cachedQuality,
              prefQuality: pref,
            ) &&
            t.cachedQuality == pref &&
            t.streamUrl != null;
        if (!canUpgrade) continue;
        // Keep the DB entry (and the old file) until the replacement is
        // verified; the download service updates it afterwards.
        targets.add(t.copyWith(isCached: false));
        continue;
      }
      targets.add(t);
    }

    _cacheDownloadService.setTargetTracks(targets);
  }

  bool _needsResolve = false;

  Future<void> _resolveAndAppendNextTrack() async {
    if (_disposed) return;
    if (_queue.currentIndex < 0) return;
    _needsResolve = true;
    if (_isResolvingNext) return;
    _isResolvingNext = true;

    try {
      while (_needsResolve) {
        _needsResolve = false;
        final int sessionId = _queueSessionId;

        while (true) {
          if (_isStale(sessionId)) break;

          final int currentPlaylistLen =
              _audioService.player.sequence?.length ?? 0;
          final int playerIndex = _audioService.player.currentIndex ?? 0;

          // Keep exactly 2 tracks ahead to ensure the 'Next' button in notifications works reliably
          if (currentPlaylistLen > playerIndex + 2) {
            break;
          }
          if (_queue.repeatMode == RepeatMode.all) {
            final userQueueTracks = _queue.userTracks;

            if (userQueueTracks.isNotEmpty) {
              final ahead = currentPlaylistLen - playerIndex;
              final nextUserIndex = _queue.nextUserIndex(ahead: ahead);
              if (nextUserIndex == -1) break;
              final nextUserTrack = userQueueTracks[nextUserIndex];

              final resolvedTrack = await _resolveTrack(nextUserTrack);
              if (_isStale(sessionId)) break;

              if (resolvedTrack != null) {
                _consecutiveResolveFailures = 0;
                _queue.replaceBySourceId(
                  resolvedTrack.sourceId,
                  resolvedTrack,
                );

                final isLocal = resolvedTrack.isCached &&
                    resolvedTrack.localAudioPath != null;
                final uri = isLocal
                    ? resolvedTrack.localAudioPath!
                    : resolvedTrack.streamUrl!;

                final source = _audioService.createAudioSourceFromTrack(
                    uri, resolvedTrack,
                    headers: _trackHeaders[resolvedTrack.sourceId],
                    isLocal: isLocal);
                await _audioService.appendToPlaylist(source);
                if (_isStale(sessionId)) break;
                _updateCacheTargets();
                continue; // check again
              } else {
                _consecutiveResolveFailures++;
                _log.d(
                    'Resolve failed (repeat-all) $_consecutiveResolveFailures/3');
                if (_consecutiveResolveFailures < 3) {
                  await Future.delayed(const Duration(seconds: 2));
                  if (_isStale(sessionId)) break;
                  continue;
                } else {
                  state = state.copyWith(
                      errorMessage:
                          '3 tracks failed to resolve — playback paused');
                  break;
                }
              }
            } else {
              break;
            }
          } else {
            // ── NORMAL / NO-REPEAT MODE ──
            final int nextIndex = _windowStartQueueIndex + currentPlaylistLen;
            if (nextIndex >= _queue.length) {
              await _fetchAndAppendAutoQueue();
              if (_isStale(sessionId)) break;
            } else if (_queue.length - nextIndex <= 2) {
              _fetchAndAppendAutoQueue(); // fire and forget
            }

            if (nextIndex >= _queue.length) {
              _updateCacheTargets();
              break;
            }

            final nextTrack = _queue.trackAt(nextIndex);
            if (nextTrack == null) {
              _updateCacheTargets();
              break;
            }
            final resolvedTrack = await _resolveTrack(nextTrack);
            if (_isStale(sessionId)) break;

            if (resolvedTrack != null) {
              _consecutiveResolveFailures = 0;
              _queue.replaceAt(nextIndex, resolvedTrack);
              final isLocal = resolvedTrack.isCached &&
                  resolvedTrack.localAudioPath != null;
              final uri = isLocal
                  ? resolvedTrack.localAudioPath!
                  : resolvedTrack.streamUrl!;

              final source = _audioService.createAudioSourceFromTrack(
                  uri, resolvedTrack,
                  headers: _trackHeaders[resolvedTrack.sourceId],
                  isLocal: isLocal);
              await _audioService.appendToPlaylist(source);
              if (_isStale(sessionId)) break;
              _updateCacheTargets();
              continue; // check again
            } else {
              _consecutiveResolveFailures++;
              _log.d(
                  'Resolve failed for next track $nextIndex ($_consecutiveResolveFailures/3)');
              if (_consecutiveResolveFailures < 3) {
                // Skip this unplayable track and try next after 2s
                _queue.removeAt(nextIndex);
                _syncQueueState();
                await Future.delayed(const Duration(seconds: 2));
                if (_isStale(sessionId)) break;
                continue;
              } else {
                state = state.copyWith(
                    errorMessage:
                        '3 tracks failed to resolve — playback paused');
                break;
              }
            }
          }
        }
      }
    } catch (e) {
      _log.d('Exception in _resolveAndAppendNextTrack: $e');
    } finally {
      _isResolvingNext = false;
    }
  }

  /// Premium: Add to Queue / Play Next — konsisten tanpa replace current
  Future<void> addToQueue(Track track, {bool playNext = false}) async {
    if (_queue.isEmpty) {
      await playTrack(track);
      return;
    }

    final result = _queue.enqueue(track, playNext: playNext);
    _syncQueueState();
    _syncWindowAnchor();

    // Rebuild upcoming window if inserted within player window
    final playlistLen = _audioService.player.sequence?.length ?? 0;
    final withinWindow = result.insertIndex >= _windowStartQueueIndex &&
        result.insertIndex < _windowStartQueueIndex + playlistLen + 3;
    if (withinWindow) {
      await _rebuildUpcoming();
    }
    _scheduleSaveQueue();
  }

  Future<void> addAllToQueue(List<Track> tracks,
      {bool playNext = false}) async {
    if (tracks.isEmpty) return;
    if (_queue.isEmpty) {
      await playTrack(tracks.first, queue: tracks);
      return;
    }

    _queue.enqueueAll(tracks, playNext: playNext);
    _syncQueueState();
    await _rebuildUpcoming();
    _scheduleSaveQueue();
  }

  Future<void> _fetchAndAppendAutoQueue() async {
    if (_disposed) return;
    if (_isFetchingUpNext) return;
    if (_queue.isEmpty) return;
    // Premium tradeoff #5: Shuffle ON → auto-queue OFF (Spotify)
    if (_queue.shuffleEnabled) return;

    final sessionId = _queueSessionId;
    _isFetchingUpNext = true;
    try {
      // Use the very last track in the queue as the seed to generate infinite recommendations.
      final seedTrack = _queue.lastTrack;
      if (seedTrack == null) return;

      final upNextData = await _apiService.getUpNext(seedTrack.sourceId);
      // A newer session owns the queue now: never append its results.
      if (_isStale(sessionId)) return;

      if (upNextData.isNotEmpty) {
        final newTracks = upNextData
            .map((json) => Track.fromJson(json as Map<String, dynamic>))
            .toList();

        // Prevent duplicating tracks already in queue
        final existingIds = _queue.sourceIds;
        final tracksToAdd = newTracks
            .where((t) => !existingIds.contains(t.sourceId))
            .take(10)
            .toList();

        if (tracksToAdd.isNotEmpty) {
          final added = _queue.appendAuto(tracksToAdd);
          if (added > 0) _syncQueueState();
        }
      }
    } catch (e) {
      _log.d('Failed to fetch auto queue: $e');
    } finally {
      // Only the owning session may clear the flag: a newer fetch may already
      // have set it for a different queue.
      if (_isCurrentSession(sessionId)) {
        _isFetchingUpNext = false;
      }
    }
  }

  Future<Track?> _resolveTrack(Track track) async {
    if (_disposed) return null;
    // Local device songs: ponytail — jangan blok dengan File.exists per track (lag).
    // File stat dihapus; jika file hilang, playback akan fail dan akan di-clean next scan atau saat error.
    if (track.source == TrackSource.local) {
      if (track.localAudioPath != null && track.localAudioPath!.isNotEmpty) {
        return track;
      }
      return null;
    }

    final settings = _ref.read(appSettingsProvider).value;
    final prefQuality = settings?.preferredAudioQuality ?? AudioQuality.medium;
    final prefQualityStr = prefQuality.name;

    int qualityIndex(String? q) {
      if (q == 'high') return 2;
      if (q == 'medium') return 1;
      return 0; // low or null
    }

    bool shouldStreamOnly = false;
    bool upgradePending = false;

    // If the track is marked as cached, verify the file actually exists.
    if (track.isCached && track.localAudioPath != null) {
      final fileExists = await File(track.localAudioPath!).exists();
      if (fileExists) {
        final prefIdx = qualityIndex(prefQualityStr);
        final cacheIdx = qualityIndex(track.cachedQuality);
        if (prefIdx > cacheIdx) {
          // Keep the old file and its database metadata until a verified
          // replacement exists: the cached copy must stay playable offline.
          upgradePending = true;
        } else if (prefIdx < cacheIdx) {
          shouldStreamOnly = true;
          // Don't overwrite the high-quality DB entry! Just clear memory so it streams low quality
          track = track.copyWith(isCached: false, localAudioPath: null);
        } else {
          return track; // File exists and quality matches or is better
        }
      } else {
        // File is missing. Strip cache flags so we don't try to play a missing file.
        track = track.copyWith(isCached: false, localAudioPath: null);
        await _trackRepo.updateTrack(track);
      }
    }

    if (_disposed) return null;
    final isOnline = _ref.read(connectivityProvider).value ?? true;
    if (!isOnline) {
      if (upgradePending) {
        // Offline: the existing download is still the best copy available.
        return track;
      }
      _log.d("Offline and track not cached");
      return null;
    }

    // URLs from the old androidSdkless/ios clients only serve ~1 MiB on
    // music content. Refresh them once so playback starts with VISIONOS.
    final isLegacyClientUrl =
        track.streamUrl != null && !track.streamUrl!.contains('c=VISIONOS');

    // Premium: pre-refresh if expires within 15m (YT Music behavior)
    if (!isLegacyClientUrl &&
        track.streamUrl != null &&
        track.streamUrlExpiresAt != null &&
        track.streamUrlExpiresAt!
            .isAfter(DateTime.now().add(const Duration(minutes: 15)))) {
      return track;
    }
    // If expires within 15m, treat as stale and re-resolve in background but still return current if not yet expired
    final isExpiringSoon = !isLegacyClientUrl &&
        track.streamUrl != null &&
        track.streamUrlExpiresAt != null &&
        track.streamUrlExpiresAt!.isAfter(DateTime.now()) &&
        track.streamUrlExpiresAt!
            .isBefore(DateTime.now().add(const Duration(minutes: 15)));
    if (isExpiringSoon) {
      // Fire-and-forget pre-refresh for next time. The result only lands in
      // the queue if the session that asked for it is still current.
      final sessionId = _queueSessionId;
      _apiService
          .resolve(track.sourceId,
              source: track.source.name, quality: prefQualityStr)
          .then((fresh) {
        if (_disposed || !_isCurrentSession(sessionId)) return;
        final idx = _queue.indexOfSourceId(track.sourceId);
        if (idx != -1) {
          final queued = _queue.trackAt(idx);
          if (queued != null) {
            _queue.replaceAt(
              idx,
              queued.copyWith(
                streamUrl: fresh['stream_url'],
                streamUrlExpiresAt:
                    DateTime.tryParse(fresh['expires_at'] ?? ''),
              ),
            );
            _syncQueueState();
          }
        }
      }).catchError((_) {});
      return track; // Use current URL for now, fresh will be used next time
    }

    try {
      final resolveData = await _apiService.resolve(
        track.sourceId,
        source: track.source.name,
        quality: prefQualityStr,
      );
      final rawHeaders = resolveData['headers'];
      if (rawHeaders != null) {
        _trackHeaders[track.sourceId] = rawHeaders.map<String, String>(
            (key, value) => MapEntry(key.toString(), value.toString()));
      }

      final updatedTrack = track.copyWith(
        streamUrl: resolveData['stream_url'],
        streamUrlExpiresAt: DateTime.tryParse(resolveData['expires_at'] ?? ''),
        audioFormat: resolveData['format'],
        bitrateKbps: resolveData['bitrate_kbps'],
        fileSizeBytes: resolveData['file_size_bytes'],
        cachedQuality: prefQualityStr,
        isCached: false, // Reset cache flags in case the file was missing
        localAudioPath: null,
      );

      if (!shouldStreamOnly) {
        await _trackRepo.saveTrack(updatedTrack);
      }
      return updatedTrack;
    } catch (e) {
      _log.d("Resolve error: $e");
      return null;
    }
  }

  Map<String, String>? getHeaders(String sourceId) {
    return _trackHeaders[sourceId];
  }

  /// Live progress streams exposed for the progress providers. [PlayerState]
  /// intentionally does not carry position ticks: only widgets that render
  /// progress should rebuild.
  Stream<Duration> get positionStream => _audioService.player.positionStream;
  Stream<Duration?> get durationStream => _audioService.player.durationStream;

  Future<void> play() async => await _audioService.play();
  Future<void> pause() async => await _audioService.pause();
  Future<void> stop() async {
    // An explicit stop invalidates any in-flight resolve or 403 recovery.
    _beginSession();
    await _audioService.stop();
  }

  Future<void> seek(Duration position) async =>
      await _audioService.seek(position);

  Future<void> togglePlayPause() async {
    if (state.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> playNext() async {
    final raw = _ref.read(appSettingsProvider).value?.crossfadeSeconds ?? 0;
    final crossfade = raw.clamp(0, 12);
    _log.d(
        'playNext crossfade=$crossfade (raw $raw) queueIdx=${_queue.currentIndex} len=${_queue.length} hasNext=${_audioService.player.hasNext}');
    // Premium queue-aware: jangan andalkan player.hasNext saja (setelah restore player hanya punya current)
    if (_queue.currentIndex < _queue.length - 1) {
      if (_audioService.player.hasNext) {
        if (crossfade > 0) {
          await _audioService.crossfadeToNext(crossfade);
        } else {
          await _audioService.player.seekToNext();
        }
      } else {
        // Player window belum ada next (habis restore) → skip via queue
        await skipToQueueItem(_queue.currentIndex + 1);
      }
      return;
    }
    // End of queue
    if (_queue.isNotEmpty) {
      await _fetchAndAppendAutoQueue();
      if (_audioService.player.hasNext) {
        if (crossfade > 0) {
          await _audioService.crossfadeToNext(crossfade);
        } else {
          await _audioService.player.seekToNext();
        }
      } else if (_queue.currentIndex < _queue.length - 1) {
        // AutoQueue baru menambah queue
        await skipToQueueItem(_queue.currentIndex + 1);
      } else {
        await _audioService.player.seek(Duration.zero);
      }
    }
  }

  Future<void> playPrevious() async {
    final raw = _ref.read(appSettingsProvider).value?.crossfadeSeconds ?? 0;
    final crossfade = raw.clamp(0, 12);
    _log.d(
        'playPrevious crossfade=$crossfade queueIdx=${_queue.currentIndex} hasPrev=${_audioService.player.hasPrevious}');
    if (_audioService.player.position.inSeconds > 3) {
      await _audioService.player.seek(Duration.zero);
      return;
    }
    // Premium queue-aware: hasPrevious di player hanya true jika window ada prev
    if (_queue.currentIndex > 0) {
      if (_audioService.player.hasPrevious) {
        if (crossfade > 0) {
          await _audioService.crossfadeToPrevious(crossfade);
        } else {
          await _audioService.player.seekToPrevious();
        }
      } else {
        // Setelah restore player cuma punya current → pakai queue
        await skipToQueueItem(_queue.currentIndex - 1);
      }
    } else {
      await _audioService.player.seek(Duration.zero);
    }
  }

  /// Selects and plays a queue index. On failure the stale player window is
  /// cleared so the previous track cannot keep playing behind the error state.
  Future<void> skipToQueueItem(int index) async {
    if (!_queue.select(index)) return;

    final sessionId = _beginSession();

    state = state.clearError();
    _syncQueueState();

    final track = _queue.currentTrack;
    if (track == null) return;
    final resolvedTrack = await _resolveTrack(track);
    if (!_isCurrentSession(sessionId)) return;
    if (resolvedTrack == null) {
      state = state.copyWith(
          errorMessage:
              'Failed to resolve "${track.title}". Please check your connection.');
      await _stopPlayerWindow();
      return;
    }

    _queue.replaceCurrent(resolvedTrack);
    _syncQueueState();

    final isLocal =
        resolvedTrack.isCached && resolvedTrack.localAudioPath != null;
    final uri =
        isLocal ? resolvedTrack.localAudioPath! : resolvedTrack.streamUrl!;

    final source = _audioService.createAudioSourceFromTrack(uri, resolvedTrack,
        headers: _trackHeaders[resolvedTrack.sourceId], isLocal: isLocal);

    try {
      await _audioService.startPlaylist([source]);
      if (!_isCurrentSession(sessionId)) return;
      _windowStartQueueIndex = _queue.currentIndex;
      await _audioService.play();
    } catch (e) {
      if (!_isCurrentSession(sessionId)) return;
      _log.d('Failed to play track: $e');
      state = state.copyWith(
          errorMessage:
              'Network error: Failed to stream track. Please check connection.');
      await _stopPlayerWindow();
      return;
    }

    if (!_isCurrentSession(sessionId)) return;
    _updateCacheTargets();

    await _recordPlayHistory(resolvedTrack);

    _resolveAndAppendNextTrack();
    _scheduleSaveQueue();
  }

  Future<void> toggleRepeat() async {
    final nextMode = _loopModeFromRepeat(_queue.cycleRepeat());
    await _audioService.setRepeatMode(nextMode);
    state = state.copyWith(loopMode: nextMode);
    _scheduleSaveQueue();
  }

  Future<void> toggleShuffle() async {
    if (_queue.isEmpty) return;

    _queue.toggleShuffle();
    _syncQueueState();
    if (_queue.currentIndex < 0) {
      _scheduleSaveQueue();
      return;
    }

    // Clear the upcoming tracks in the player's playlist and resolve the new next track.
    await _audioService.clearUpcoming();
    _syncWindowAnchor();
    _isResolvingNext = false;
    _resolveAndAppendNextTrack();
    _scheduleSaveQueue();
  }

  Future<void> toggleLike() async {
    final currentTrack = state.currentTrack;
    if (currentTrack == null) return;

    final newStatus = !currentTrack.isLiked;
    final updatedTrack = currentTrack.copyWith(isLiked: newStatus);

    // Update state first for instant UI response
    state = state.copyWith(currentTrack: updatedTrack);

    // Also update in queue
    if (_queue.currentIndex != -1) {
      _queue.replaceCurrent(updatedTrack);
    }

    // Save to DB
    await _trackRepo.updateTrack(updatedTrack);

    // Invalidate library providers so Liked Songs playlist UI updates
    _ref.invalidate(allPlaylistsProvider);
    _ref.invalidate(playlistTracksProvider);
  }

  /// Premium: swipe down mini-player dismiss — stop + clear queue & state + cancel sleep timer
  Future<void> dismissPlayer() async {
    // Invalidate in-flight resolves and recoveries before touching audio.
    _beginSession();
    try {
      await _audioService.stop();
    } catch (_) {
      // Best-effort stop; there is no state to clean up here.
    }
    // Cancel sleep timer yang masih aktif
    try {
      _ref.read(sleepTimerProvider.notifier).cancelIfActive();
    } catch (e) {
      _log.d('Sleep timer cancel failed: $e');
    }
    _queue.clear();
    _windowStartQueueIndex = 0;
    _clearPlayerState();
    // clear persisted queue
    try {
      final queueRepo = _ref.read(queueRepositoryProvider);
      (await queueRepo.clear()).orThrow();
    } catch (e) {
      _log.d('Queue clear failed: $e');
    }
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final result = _queue.reorder(oldIndex, newIndex);
    if (result == null) return;

    _syncQueueState();

    // Player's ConcatenatingAudioSource only holds current + 2 ahead.
    // If reordered indices are within player's window, a direct move keeps hasNext true instantly.
    // Otherwise, rebuild upcoming via clear+re-resolve.
    final playlistLen = _audioService.player.sequence?.length ?? 0;
    final playlistOldIndex = result.fromIndex - _windowStartQueueIndex;
    final playlistNewIndex = result.toIndex - _windowStartQueueIndex;
    final withinWindow = playlistOldIndex >= 0 &&
        playlistNewIndex >= 0 &&
        playlistOldIndex < playlistLen &&
        playlistNewIndex < playlistLen;
    if (withinWindow) {
      try {
        await _audioService.moveInPlaylist(playlistOldIndex, playlistNewIndex);
      } catch (e) {
        _log.d('reorderQueue move failed: $e — rebuilding');
        await _rebuildUpcoming();
      }
    } else {
      await _rebuildUpcoming();
    }
    _scheduleSaveQueue();
  }

  Future<void> removeFromQueue(int index) async {
    final result = _queue.removeAt(index);
    if (result == null) return;

    _syncQueueState();

    if (result.wasCurrent) {
      if (result.isEmpty) {
        try {
          await _audioService.stop();
        } catch (e) {
          _log.w('Player stop failed while clearing queue', error: e);
        }
        _beginSession();
        _windowStartQueueIndex = 0;
        _clearPlayerState();
        try {
          (await _ref.read(queueRepositoryProvider).clear()).orThrow();
        } catch (e) {
          _log.w('Persisted queue clear failed', error: e);
        }
        return;
      }

      // Q8: current removed -> move playback to the next track via skip path.
      // No next entry: stop playback but keep the queue (PLAYBACK_SPEC §1.8).
      if (result.currentTrack == null) {
        await _stopAndKeepQueue();
        _scheduleSaveQueue();
        return;
      }
      // Q8: current removed -> move playback to the next track via skip path.
      // Failure clears the stale window; the queue itself is kept.
      await skipToQueueItem(_queue.currentIndex);
      _scheduleSaveQueue();
      return;
    }

    // Player only holds a window around current — remove directly when the
    // entry is in that window (including entries before current, so a deleted
    // track cannot be replayed via Previous); otherwise rebuild.
    final playlistLen = _audioService.player.sequence?.length ?? 0;
    final playlistIndex = index - _windowStartQueueIndex;
    final playerIndex = _audioService.player.currentIndex;
    final withinWindow = playerIndex != null &&
        playlistIndex >= 0 &&
        playlistIndex < playlistLen &&
        playlistIndex != playerIndex;
    if (withinWindow) {
      try {
        await _audioService.removeFromPlaylist(playlistIndex);
      } catch (e) {
        _log.d('removeFromQueue direct remove failed: $e — rebuilding');
        await _rebuildUpcoming();
      }
    } else {
      await _rebuildUpcoming();
    }
    _scheduleSaveQueue();
  }

  Future<void> saveQueueState() async {
    if (_queue.isEmpty) return;
    final queueRepo = _ref.read(queueRepositoryProvider);
    final snapshot = _queue.snapshot();
    final items = QueueSnapshotMapper.toItemModels(snapshot);
    final qState = QueueSnapshotMapper.toStateModel(
      snapshot,
      currentPositionMs: _audioService.player.position.inMilliseconds,
    );
    // Atomic: clear + putAll dalam satu txn via repository (crash-safe)
    (await queueRepo.replaceQueue(items: items, state: qState)).orThrow();
  }

  Future<void> restoreQueueState() async {
    // Restore is a session of its own: any user action while it runs (play,
    // skip, dismiss, new quality) starts a newer session and makes every
    // remaining restore step a no-op.
    final sessionId = _beginSession();
    final queueRepo = _ref.read(queueRepositoryProvider);
    final qState = (await queueRepo.getState()).orThrow();
    if (!_isCurrentSession(sessionId)) return;
    if (qState == null) return;

    final items = (await queueRepo.getItems()).orThrow();
    if (!_isCurrentSession(sessionId)) return;
    if (items.isEmpty) return;

    // Premium single OR query per chunk 80 — tidak N+1
    final trackIds = items.map((i) => i.trackId).toSet().toList();
    final tracks = (await _trackRepo.getTracksBySourceIds(trackIds)).orThrow();
    if (!_isCurrentSession(sessionId)) return;
    if (tracks.isEmpty) return;

    final snapshot = QueueSnapshotMapper.toSnapshot(
      items: items,
      state: qState,
      tracksById: {for (final track in tracks) track.sourceId: track},
    );
    if (snapshot.entries.isEmpty) return;

    _queue = PlayQueue.fromSnapshot(snapshot);
    _syncQueueState();
    if (_queue.currentIndex < 0) return;

    // Setup player but DO NOT auto play — premium: load window prev+current+next2 agar hasPrevious/hasNext benar setelah restore
    final loopMode = _loopModeFromRepeat(_queue.repeatMode);
    await _audioService.setRepeatMode(loopMode);
    if (!_isCurrentSession(sessionId)) return;

    // Build window: [prev, current, next, next2] — resolve masing-masing
    final windowIndices = <int>[];
    for (final d in [-1, 0, 1, 2]) {
      final idx = _queue.currentIndex + d;
      if (idx >= 0 && idx < _queue.length) windowIndices.add(idx);
    }
    final windowSources = <AudioSource>[];
    int initialIndexInWindow = 0;
    for (final idx in windowIndices) {
      var t = _queue.trackAt(idx);
      if (t == null) continue;
      // Resolve hanya jika belum ada streamUrl dan bukan cached
      if (idx == _queue.currentIndex || !t.isCached) {
        final resolved = await _resolveTrack(t);
        if (!_isCurrentSession(sessionId)) return;
        if (resolved != null) {
          t = resolved;
          _queue.replaceAt(idx, t);
        }
      }
      final isLocal = t.isCached && t.localAudioPath != null;
      final uri = isLocal ? t.localAudioPath! : (t.streamUrl ?? '');
      if (uri.isEmpty) continue;
      // Skip jika streamUrl belum resolve dan bukan cached (mis offline)
      if (!isLocal && (t.streamUrl == null || t.streamUrl!.isEmpty)) continue;
      final src = _audioService.createAudioSourceFromTrack(uri, t,
          headers: _trackHeaders[t.sourceId], isLocal: isLocal);
      windowSources.add(src);
      if (idx == _queue.currentIndex) {
        initialIndexInWindow = windowSources.length - 1;
      }
    }

    if (!_isCurrentSession(sessionId)) return;

    if (windowSources.isNotEmpty) {
      // Update state dengan track yang sudah resolve (untuk notifikasi)
      _syncQueueState();
      await _audioService.startPlaylist(windowSources,
          initialIndex: initialIndexInWindow);
      if (!_isCurrentSession(sessionId)) return;
      _syncWindowAnchor();

      if (qState.currentPositionMs > 0) {
        await _audioService
            .seek(Duration(milliseconds: qState.currentPositionMs));
      }
      if (!_isCurrentSession(sessionId)) return;

      _updateCacheTargets();
      _resolveAndAppendNextTrack();
    } else {
      // Fallback single current jika window kosong
      final currentTrack = _queue.currentTrack;
      if (currentTrack == null) return;
      final resolvedTrack = await _resolveTrack(currentTrack);
      if (!_isCurrentSession(sessionId)) return;
      if (resolvedTrack != null) {
        _queue.replaceCurrent(resolvedTrack);
        _syncQueueState();
        final isLocal =
            resolvedTrack.isCached && resolvedTrack.localAudioPath != null;
        final uri =
            isLocal ? resolvedTrack.localAudioPath! : resolvedTrack.streamUrl!;
        final source = _audioService.createAudioSourceFromTrack(
            uri, resolvedTrack,
            headers: _trackHeaders[resolvedTrack.sourceId], isLocal: isLocal);
        await _audioService.startPlaylist([source]);
        if (!_isCurrentSession(sessionId)) return;
        _windowStartQueueIndex = _queue.currentIndex;
        if (qState.currentPositionMs > 0) {
          await _audioService
              .seek(Duration(milliseconds: qState.currentPositionMs));
        }
        if (!_isCurrentSession(sessionId)) return;
        _updateCacheTargets();
        _resolveAndAppendNextTrack();
      }
    }
  }
}
