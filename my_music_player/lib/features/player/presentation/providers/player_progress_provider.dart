import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'player_controller.dart';

/// Live playback position, kept out of [PlayerState].
///
/// Screens that only need track metadata watch [playerControllerProvider] and
/// stay still while the engine reports progress; widgets that actually render
/// progress watch this provider instead.
final playerPositionProvider = StreamProvider<Duration>((ref) {
  final controller = ref.watch(playerControllerProvider.notifier);
  return controller.positionStream;
});

/// Live media duration, kept out of [PlayerState] for the same reason as
/// [playerPositionProvider].
final playerDurationProvider = StreamProvider<Duration>((ref) {
  final controller = ref.watch(playerControllerProvider.notifier);
  return controller.durationStream
      .where((duration) => duration != null)
      .cast<Duration>();
});

/// Position and duration for progress widgets.
///
/// Until the engine streams its first value (for example a restored queue
/// that is still paused) the snapshot kept in [PlayerState] is used, so a
/// restored session renders the right time before playback resumes.
final playerProgressProvider = Provider<PlayerProgress>((ref) {
  final snapshot = ref.watch(
    playerControllerProvider.select((s) => (s.position, s.duration)),
  );
  final position = ref.watch(playerPositionProvider).valueOrNull;
  final duration = ref.watch(playerDurationProvider).valueOrNull;
  return PlayerProgress(
    position: position ?? snapshot.$1,
    duration: duration ?? snapshot.$2,
  );
});

/// Position and duration of the current playback, as rendered by progress
/// widgets.
class PlayerProgress {
  const PlayerProgress({required this.position, required this.duration});

  final Duration position;
  final Duration duration;
}
