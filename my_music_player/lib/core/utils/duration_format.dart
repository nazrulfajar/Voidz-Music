/// `m:ss` clock label, e.g. `3:07`.
///
/// Minutes are not wrapped at the hour: a 62 minute item reads `62:00`, which
/// is what the queue's running-time labels expect.
String formatClockDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Track length from milliseconds: `m:ss`, or `h:mm:ss` past an hour.
///
/// Unknown lengths (zero or negative) render as an em dash instead of `0:00`,
/// so an unresolved stream is not mistaken for an empty track.
String formatTrackDuration(int milliseconds) {
  if (milliseconds <= 0) return '—';
  final duration = Duration(milliseconds: milliseconds);
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  if (duration.inHours > 0) {
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    return '${duration.inHours}:$minutes:$seconds';
  }
  return '${duration.inMinutes}:$seconds';
}
