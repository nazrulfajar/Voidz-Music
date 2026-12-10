import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/utils/duration_format.dart';

void main() {
  group('formatClockDuration', () {
    test('formats minutes and padded seconds', () {
      expect(
          formatClockDuration(const Duration(minutes: 3, seconds: 7)), '3:07');
      expect(formatClockDuration(const Duration(seconds: 59)), '0:59');
      expect(formatClockDuration(Duration.zero), '0:00');
    });

    test('keeps total minutes past an hour, matching the queue label', () {
      expect(
          formatClockDuration(const Duration(hours: 1, minutes: 2)), '62:00');
    });
  });

  group('formatTrackDuration', () {
    test('uses a placeholder for unknown or empty durations', () {
      expect(formatTrackDuration(0), '—');
      expect(formatTrackDuration(-5), '—');
    });

    test('formats m:ss below an hour and h:mm:ss above', () {
      expect(
          formatTrackDuration(
              const Duration(minutes: 3, seconds: 7).inMilliseconds),
          '3:07');
      expect(
        formatTrackDuration(
          const Duration(hours: 2, minutes: 4, seconds: 9).inMilliseconds,
        ),
        '2:04:09',
      );
    });
  });
}
