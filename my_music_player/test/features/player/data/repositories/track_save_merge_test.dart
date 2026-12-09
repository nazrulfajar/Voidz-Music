import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/features/player/data/repositories/track_repository_impl.dart';
import 'package:my_music_player/features/player/domain/entities/track.dart';

Track _track({
  bool isCached = false,
  String? localAudioPath,
  String? localThumbnailPath,
  String? cachedQuality,
  int? fileSizeBytes,
}) {
  return Track(
    sourceId: 'a',
    title: 'Track A',
    durationMs: 1000,
    source: TrackSource.youtube,
    isCached: isCached,
    localAudioPath: localAudioPath,
    localThumbnailPath: localThumbnailPath,
    cachedQuality: cachedQuality,
    fileSizeBytes: fileSizeBytes,
  );
}

void main() {
  group('mergeTrackForSave', () {
    test('a network track does not erase an existing cached copy', () {
      final existing = _track(
        isCached: true,
        localAudioPath: 'C:/cache/a_medium_opus.opus',
        localThumbnailPath: 'C:/cache/a_thumb_w600.jpg',
        cachedQuality: 'medium',
        fileSizeBytes: 1234,
      );
      final incoming = Track(
        sourceId: 'a',
        title: 'Track A',
        durationMs: 1000,
        source: TrackSource.youtube,
        streamUrl: 'https://stream.example/a',
        cachedQuality: 'high',
      );

      final merged = mergeTrackForSave(incoming, existing);

      expect(merged.isCached, isTrue);
      expect(merged.localAudioPath, existing.localAudioPath);
      expect(merged.localThumbnailPath, existing.localThumbnailPath);
      expect(merged.cachedQuality, 'medium');
      expect(merged.fileSizeBytes, 1234);
      expect(merged.streamUrl, 'https://stream.example/a');
    });

    test('a track that carries its own cache fields wins', () {
      final existing = _track(
        isCached: true,
        localAudioPath: 'C:/cache/old.opus',
        cachedQuality: 'medium',
      );
      final incoming = _track(
        isCached: true,
        localAudioPath: 'C:/cache/new.opus',
        cachedQuality: 'high',
      );

      final merged = mergeTrackForSave(incoming, existing);

      expect(merged.localAudioPath, 'C:/cache/new.opus');
      expect(merged.cachedQuality, 'high');
    });

    test('an existing uncached track is left untouched', () {
      final incoming = _track(localAudioPath: null);
      final merged = mergeTrackForSave(incoming, _track());

      expect(merged.isCached, isFalse);
      expect(merged.localAudioPath, isNull);
    });

    test('a fresh thumbnail from the incoming track is kept', () {
      final existing = _track(
        isCached: true,
        localAudioPath: 'C:/cache/a.opus',
        localThumbnailPath: 'C:/cache/old_thumb.jpg',
      );
      final incoming = _track(localThumbnailPath: 'C:/cache/new_thumb.jpg');

      final merged = mergeTrackForSave(incoming, existing);

      expect(merged.localThumbnailPath, 'C:/cache/new_thumb.jpg');
      expect(merged.localAudioPath, 'C:/cache/a.opus');
    });
  });
}
