import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:isar/isar.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/domain/entities/app_settings.dart';
import '../../domain/repositories/settings_repository.dart';
import '../models/app_settings_model.dart';

/// Isar-backed [SettingsRepository].
///
/// Reads emit a domain [AppSettings] snapshot. Writes load the singleton
/// row, patch the single field, and put the same row back inside one
/// transaction, so hidden fields (legacy backend URL, schema version,
/// cache-migration marker) and every other stored value are preserved
/// exactly as loaded.
class SettingsRepositoryImpl implements SettingsRepository {
  SettingsRepositoryImpl(this._isar);

  final Isar _isar;

  @override
  Stream<Either<Failure, AppSettings>> watch() async* {
    try {
      await for (final settings
          in _isar.appSettingsModels.watchObject(1, fireImmediately: true)) {
        yield Right<Failure, AppSettings>(
          _toSnapshot(settings ?? AppSettingsModel()),
        );
      }
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) rethrow;
      yield Left(CacheFailure('Failed to load settings: $error'));
    }
  }

  AppSettings _toSnapshot(AppSettingsModel model) => AppSettings(
        enableYoutubeSource: model.enableYoutubeSource,
        preferredAudioQuality: model.preferredAudioQuality,
        maxCacheSizeBytes: model.maxCacheSizeBytes,
        autoCacheEnabled: model.autoCacheEnabled,
        wifiOnlyDownload: model.wifiOnlyDownload,
        resumeOnStartup: model.resumeOnStartup,
        audioFocusPause: model.audioFocusPause,
        crossfadeSeconds: model.crossfadeSeconds,
        appThemeMode: model.appThemeMode,
        appLanguageMode: model.appLanguageMode,
      );

  Future<Either<Failure, void>> _patch(
    void Function(AppSettingsModel settings) change,
  ) {
    return guardRepositoryCall(
      () async {
        await _isar.writeTxn(() async {
          final settings =
              await _isar.appSettingsModels.get(1) ?? AppSettingsModel();
          change(settings);
          await _isar.appSettingsModels.put(settings);
        });
      },
      onError: (error) => CacheFailure('Failed to save settings: $error'),
    );
  }

  @override
  Future<Either<Failure, void>> setEnableYoutubeSource(bool enabled) =>
      _patch((settings) => settings.enableYoutubeSource = enabled);

  @override
  Future<Either<Failure, void>> setPreferredAudioQuality(
    AudioQuality quality,
  ) =>
      _patch((settings) => settings.preferredAudioQuality = quality);

  @override
  Future<Either<Failure, void>> setMaxCacheSizeBytes(int bytes) =>
      _patch((settings) => settings.maxCacheSizeBytes = bytes);

  @override
  Future<Either<Failure, void>> setAutoCacheEnabled(bool enabled) =>
      _patch((settings) => settings.autoCacheEnabled = enabled);

  @override
  Future<Either<Failure, void>> setWifiOnlyDownload(bool enabled) =>
      _patch((settings) => settings.wifiOnlyDownload = enabled);

  @override
  Future<Either<Failure, void>> setResumeOnStartup(bool enabled) =>
      _patch((settings) => settings.resumeOnStartup = enabled);

  @override
  Future<Either<Failure, void>> setAudioFocusPause(bool enabled) =>
      _patch((settings) => settings.audioFocusPause = enabled);

  @override
  Future<Either<Failure, void>> setCrossfadeSeconds(int seconds) =>
      _patch((settings) => settings.crossfadeSeconds = seconds);

  @override
  Future<Either<Failure, void>> setAppThemeMode(AppThemeMode mode) =>
      _patch((settings) => settings.appThemeMode = mode);

  @override
  Future<Either<Failure, void>> setAppLanguageMode(AppLanguageMode mode) =>
      _patch((settings) => settings.appLanguageMode = mode);
}
