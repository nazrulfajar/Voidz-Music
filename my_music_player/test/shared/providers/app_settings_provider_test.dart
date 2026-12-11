import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/settings/di/settings_providers.dart';
import 'package:my_music_player/features/settings/domain/entities/app_settings.dart'
    as legacy_entity;
import 'package:my_music_player/features/settings/domain/repositories/settings_repository.dart';
import 'package:my_music_player/features/settings/presentation/providers/settings_provider.dart'
    as legacy_provider;
import 'package:my_music_player/main.dart' show appSettingsOverride;
import 'package:my_music_player/shared/domain/entities/app_settings.dart';
import 'package:my_music_player/shared/providers/app_settings_provider.dart';

class _FakeSettingsRepository extends Fake implements SettingsRepository {
  _FakeSettingsRepository(this._stream);

  final Stream<Either<Failure, AppSettings>> _stream;
  int watchCalls = 0;

  @override
  Stream<Either<Failure, AppSettings>> watch() {
    watchCalls++;
    return _stream;
  }
}

void main() {
  group('shared AppSettings snapshot', () {
    test('keeps the SCHEMA startup defaults', () {
      const settings = AppSettings();

      expect(settings.enableYoutubeSource, isTrue);
      expect(settings.preferredAudioQuality, AudioQuality.medium);
      expect(settings.maxCacheSizeBytes, 1073741824);
      expect(settings.autoCacheEnabled, isTrue);
      expect(settings.wifiOnlyDownload, isFalse);
      expect(settings.resumeOnStartup, isTrue);
      expect(settings.audioFocusPause, isTrue);
      expect(settings.crossfadeSeconds, 0);
      expect(settings.appThemeMode, AppThemeMode.system);
      expect(settings.appLanguageMode, AppLanguageMode.system);
    });

    test('legacy domain path forwards the one shared type', () {
      const AppSettings settings = legacy_entity.AppSettings();

      expect(settings.maxCacheSizeBytes, 1073741824);
    });
  });

  group('shared appSettingsProvider', () {
    test('legacy settings path forwards the one provider identity', () {
      expect(
        identical(legacy_provider.appSettingsProvider, appSettingsProvider),
        isTrue,
      );
    });

    test('production override emits the repository snapshot once', () async {
      const snapshot = AppSettings(crossfadeSeconds: 4);
      final repository = _FakeSettingsRepository(
        Stream.value(const Right<Failure, AppSettings>(snapshot)),
      );
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repository),
          appSettingsOverride,
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(appSettingsProvider.future), same(snapshot));
      expect(await container.read(appSettingsProvider.future), same(snapshot));
      expect(repository.watchCalls, 1);
    });

    test('production override surfaces a Left as AsyncError', () async {
      const failure = CacheFailure('Failed to load settings: disk gone');
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            _FakeSettingsRepository(
              Stream.value(const Left<Failure, AppSettings>(failure)),
            ),
          ),
          appSettingsOverride,
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(appSettingsProvider.future),
        throwsA(same(failure)),
      );
    });

    test('production override propagates Dio cancellation unchanged', () async {
      final cancel = DioException(
        requestOptions: RequestOptions(path: '/settings'),
        type: DioExceptionType.cancel,
      );
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            _FakeSettingsRepository(
              Stream<Either<Failure, AppSettings>>.error(cancel),
            ),
          ),
          appSettingsOverride,
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(appSettingsProvider.future),
        throwsA(same(cancel)),
      );
    });
  });
}
