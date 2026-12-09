import 'dart:async';

/// Runs cancelable volume ramps for crossfades.
///
/// A ramp that is aborted (by a newer ramp, a pause, or dispose) never leaves
/// the player at a half-faded volume: an abort restores full volume, and a
/// dispose stops touching the player entirely.
class VolumeFadeController {
  VolumeFadeController({
    required this.setVolume,
    required this.isPlaying,
  });

  final Future<void> Function(double volume) setVolume;
  final bool Function() isPlaying;

  int _generation = 0;
  bool _fading = false;
  bool _disposed = false;
  final Set<Completer<void>> _pendingDelays = {};

  bool get isDisposed => _disposed;
  bool get isFading => _fading;

  /// Current ramp token; a ramp only continues while its token is current.
  int get generation => _generation;

  /// Invalidates the running ramp; a newer ramp owns the volume afterwards.
  int begin() => ++_generation;

  /// Cancels the running ramp and restores full volume (pause path).
  Future<void> abortAndRestore() async {
    _generation++;
    _completeDelays();
    if (_disposed || !_fading) return;
    _fading = false;
    await setVolume(1.0);
  }

  /// Waits for [duration] unless the controller is disposed first.
  Future<void> wait(Duration duration) => _delayFor(duration);

  /// Ramps the volume from [from] to [to] over [steps] steps of [stepMs].
  ///
  /// The ramp stops early when a newer ramp starts, when playback stops
  /// (restoring full volume), or when the controller is disposed.
  Future<void> fade({
    required double from,
    required double to,
    required int steps,
    required int stepMs,
  }) async {
    final id = ++_generation;
    _fading = true;
    try {
      for (var i = 0; i <= steps; i++) {
        if (_disposed || id != _generation) return;
        final t = i / steps;
        final curved = from + (to - from) * (t * t);
        await setVolume(curved.clamp(0.0, 1.0));
        if (_disposed || id != _generation) return;
        if (!isPlaying()) {
          // Aborted mid-ramp: restore instead of leaving a half fade.
          _generation++;
          _fading = false;
          await setVolume(1.0);
          return;
        }
        await _delayFor(Duration(milliseconds: stepMs));
      }
    } finally {
      if (id == _generation) _fading = false;
    }
  }

  Future<void> _delayFor(Duration duration) {
    final completer = Completer<void>();
    _pendingDelays.add(completer);
    final timer = Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future.whenComplete(() {
      timer.cancel();
      _pendingDelays.remove(completer);
    });
  }

  void _completeDelays() {
    final pending = List<Completer<void>>.of(_pendingDelays);
    _pendingDelays.clear();
    for (final delay in pending) {
      if (!delay.isCompleted) delay.complete();
    }
  }

  void dispose() {
    _disposed = true;
    _generation++;
    _fading = false;
    _completeDelays();
  }
}
