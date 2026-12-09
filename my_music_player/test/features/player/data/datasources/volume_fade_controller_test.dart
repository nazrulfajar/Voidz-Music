import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/features/player/data/datasources/volume_fade_controller.dart';

void main() {
  test('restores volume when playback stops in the middle of a fade',
      () async {
    var playing = true;
    final volumes = <double>[];
    final fade = VolumeFadeController(
      setVolume: (volume) async {
        volumes.add(volume);
        if (volumes.length == 3) playing = false;
      },
      isPlaying: () => playing,
    );

    await fade.fade(from: 0, to: 1, steps: 10, stepMs: 1);

    expect(volumes.last, 1.0);
    expect(volumes.length, lessThan(11));
  });

  test('a newer fade cancels the previous ramp', () async {
    final volumes = <double>[];
    final fade = VolumeFadeController(
      setVolume: (volume) async => volumes.add(volume),
      isPlaying: () => true,
    );

    final first = fade.fade(from: 0, to: 1, steps: 20, stepMs: 5);
    await Future<void>.delayed(const Duration(milliseconds: 12));
    final second = fade.fade(from: 1, to: 0, steps: 4, stepMs: 1);
    await Future.wait([first, second]);

    expect(volumes.last, 0.0);
    // The first ramp was cut short instead of running to 1.0 after the
    // second one took over.
    expect(volumes.where((volume) => volume == 1.0).length, 1);
  });

  test('dispose stops the ramp and cancels its delay', () async {
    final volumes = <double>[];
    final fade = VolumeFadeController(
      setVolume: (volume) async => volumes.add(volume),
      isPlaying: () => true,
    );

    final running = fade.fade(from: 0, to: 1, steps: 50, stepMs: 50);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final beforeDispose = volumes.length;

    fade.dispose();
    await running.timeout(const Duration(seconds: 2));

    expect(volumes.length, beforeDispose);
  });

  test('abortAndRestore puts the volume back to full', () async {
    final volumes = <double>[];
    final fade = VolumeFadeController(
      setVolume: (volume) async => volumes.add(volume),
      isPlaying: () => true,
    );

    final running = fade.fade(from: 0, to: 0, steps: 50, stepMs: 50);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await fade.abortAndRestore();
    await running.timeout(const Duration(seconds: 2));

    expect(volumes.last, 1.0);
  });
}
