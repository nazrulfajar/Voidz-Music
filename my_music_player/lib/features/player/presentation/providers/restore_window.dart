import 'package:just_audio/just_audio.dart';

import '../../../../shared/domain/entities/track.dart';
import '../../domain/audio/playback_engine.dart';
import '../../domain/queue/play_queue.dart';

/// The built restore window: player sources in queue order, the index
/// of the current entry inside [sources], and whether the empty-window
/// single-current fallback produced them.
///
/// [usedFallback] selects the anchor semantics after startPlaylist:
/// a normal window re-syncs the anchor from the player sequence, the
/// fallback anchors at the queue current entry.
class RestoreWindowResult {
  const RestoreWindowResult({
    required this.sources,
    required this.initialIndex,
    required this.usedFallback,
  });

  final List<AudioSource> sources;
  final int initialIndex;
  final bool usedFallback;
}

/// Owns restore-window construction: picking the
/// prev/current/next/next+2 entries, resolving each one under the
/// per-index rules, replacing the queue entries that resolved, and
/// building the engine sources for the ones with a usable URI.
///
/// The controller keeps session ownership (isCurrent is passed per
/// call because restore replaces the PlayQueue instance), the
/// resolve I/O adapter (settings/connectivity/pre-refresh stay
/// there), queue replacement, startPlaylist, seek, anchoring, cache
/// targets, and the resolve-next kick. This module receives the
/// current queue per call and mutates it only through replaceAt /
/// replaceCurrent, exactly where the inline code did.
///
/// Every resolve is fenced: the session is re-checked after the await
/// and before the resolved track is applied or a source is created,
/// so a stale session builds nothing further. The current entry
/// always resolves; a non-current cached entry never does. When no
/// window entry yields a source, the fallback resolves the current
/// entry a second time and builds a single source from it, exactly
/// as the inline fallback did.
///
/// Returns null when the session went stale at any fence, when there
/// is no current track to fall back to, or when the fallback resolve
/// came back empty — all cases where the caller applies nothing.
class RestoreWindow {
  RestoreWindow({
    required PlaybackEngine audio,
    required Future<Track?> Function(Track track) resolveTrack,
    required Map<String, String>? Function(String sourceId) headersFor,
  })  : _audio = audio,
        _resolveTrack = resolveTrack,
        _headersFor = headersFor;

  final PlaybackEngine _audio;
  final Future<Track?> Function(Track) _resolveTrack;
  final Map<String, String>? Function(String) _headersFor;

  /// Builds the restore window for [queue] current entry.
  Future<RestoreWindowResult?> build({
    required PlayQueue queue,
    required bool Function() isCurrent,
  }) async {
    // Build window: [prev, current, next, next2] — resolve each one.
    final windowIndices = <int>[];
    for (final d in [-1, 0, 1, 2]) {
      final idx = queue.currentIndex + d;
      if (idx >= 0 && idx < queue.length) windowIndices.add(idx);
    }
    final windowSources = <AudioSource>[];
    var initialIndexInWindow = 0;
    for (final idx in windowIndices) {
      var t = queue.trackAt(idx);
      if (t == null) continue;
      // Resolve only when not cached, except current which always does.
      if (idx == queue.currentIndex || !t.isCached) {
        final resolved = await _resolveTrack(t);
        if (!isCurrent()) return null;
        if (resolved != null) {
          t = resolved;
          queue.replaceAt(idx, t);
        }
      }
      final isLocal = t.isCached && t.localAudioPath != null;
      final uri = isLocal ? t.localAudioPath! : (t.streamUrl ?? '');
      if (uri.isEmpty) continue;
      // Skip when the stream never resolved and the track is not cached.
      if (!isLocal && (t.streamUrl == null || t.streamUrl!.isEmpty)) {
        continue;
      }
      final src = _audio.createAudioSourceFromTrack(uri, t,
          headers: _headersFor(t.sourceId), isLocal: isLocal);
      windowSources.add(src);
      if (idx == queue.currentIndex) {
        initialIndexInWindow = windowSources.length - 1;
      }
    }

    if (!isCurrent()) return null;

    if (windowSources.isNotEmpty) {
      return RestoreWindowResult(
        sources: windowSources,
        initialIndex: initialIndexInWindow,
        usedFallback: false,
      );
    }

    // Fallback: single current when the window came back empty.
    final currentTrack = queue.currentTrack;
    if (currentTrack == null) return null;
    final resolvedTrack = await _resolveTrack(currentTrack);
    if (!isCurrent()) return null;
    if (resolvedTrack == null) return null;
    queue.replaceCurrent(resolvedTrack);
    final isLocal =
        resolvedTrack.isCached && resolvedTrack.localAudioPath != null;
    final uri =
        isLocal ? resolvedTrack.localAudioPath! : resolvedTrack.streamUrl!;
    final source = _audio.createAudioSourceFromTrack(uri, resolvedTrack,
        headers: _headersFor(resolvedTrack.sourceId), isLocal: isLocal);
    return RestoreWindowResult(
      sources: [source],
      initialIndex: 0,
      usedFallback: true,
    );
  }
}
