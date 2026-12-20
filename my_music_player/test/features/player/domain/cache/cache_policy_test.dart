import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/features/player/domain/cache/cache_policy.dart';

void main() {
  final policy = CachePolicy();

  group('shouldAllowDownload', () {
    test('blocks when auto-cache is disabled, even on unmetered', () {
      expect(
        policy.shouldAllowDownload(
          autoCacheEnabled: false,
          wifiOnly: false,
          isUnmetered: true,
        ),
        isFalse,
      );
      expect(
        policy.shouldAllowDownload(
          autoCacheEnabled: false,
          wifiOnly: true,
          isUnmetered: true,
        ),
        isFalse,
      );
    });

    test('allows cellular (metered) when wifi-only is off', () {
      expect(
        policy.shouldAllowDownload(
          autoCacheEnabled: true,
          wifiOnly: false,
          isUnmetered: false,
        ),
        isTrue,
      );
    });

    test('allows wifi/ethernet (unmetered) when wifi-only is on', () {
      expect(
        policy.shouldAllowDownload(
          autoCacheEnabled: true,
          wifiOnly: true,
          isUnmetered: true,
        ),
        isTrue,
      );
    });

    test('blocks cellular/none (metered) when wifi-only is on', () {
      expect(
        policy.shouldAllowDownload(
          autoCacheEnabled: true,
          wifiOnly: true,
          isUnmetered: false,
        ),
        isFalse,
      );
    });
  });
}
