import 'package:my_music_player/shared/domain/entities/track.dart';

/// Narrow seam between the upcoming-window logic and the audio engine.
///
/// The window only reads the player sequence length/index and appends an
/// already-resolved [Track]; creating the engine source (URL choice,
/// proxy headers, media item) stays inside the adapter, exactly as the
/// controller used to call it inline. One adapter ([AudioPlayerService])
/// is production; the in-memory fake in tests is the second.
abstract class WindowAudioPort {
  /// Number of sources currently in the player sequence (0 when none).
  int get sequenceLength;

  /// Index of the playing source in the sequence (0 when none).
  int get sequenceIndex;

  /// Creates the source for an already-resolved [track] and appends it
  /// to the player sequence. [headers] are the resolver headers stored
  /// for the track, forwarded unchanged to the source creation.
  Future<void> appendResolvedTrack(
    Track track, {
    Map<String, String>? headers,
  });
}
