import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../cache/di/cache_providers.dart';
import '../../../library/presentation/providers/downloaded_provider.dart';
import '../../../../shared/providers/track_repository_provider.dart';
import '../../data/models/app_settings_model.dart';
import '../../di/settings_providers.dart';
import '../../domain/entities/app_settings.dart';
import '../../domain/repositories/settings_repository.dart';

/// Temporary model facade over the domain [AppSettings] stream.
///
/// Existing consumers and test overrides still speak [AppSettingsModel];
/// migrating every override to the domain snapshot is a later GH #2
/// wave. Writes never go through this facade: [SettingsController]
/// patches through the domain [SettingsRepository], which loads and
/// mutates the stored row inside one Isar transaction.
final appSettingsProvider = StreamProvider<AppSettingsModel>((ref) {
  return ref.watch(settingsRepositoryProvider).watch().map(_toModel);
});

AppSettingsModel _toModel(AppSettings settings) => AppSettingsModel()
  ..enableYoutubeSource = settings.enableYoutubeSource
  ..preferredAudioQuality = settings.preferredAudioQuality
  ..maxCacheSizeBytes = settings.maxCacheSizeBytes
  ..autoCacheEnabled = settings.autoCacheEnabled
  ..wifiOnlyDownload = settings.wifiOnlyDownload
  ..resumeOnStartup = settings.resumeOnStartup
  ..audioFocusPause = settings.audioFocusPause
  ..crossfadeSeconds = settings.crossfadeSeconds
  ..appThemeMode = settings.appThemeMode
  ..appLanguageMode = settings.appLanguageMode;

/// Theme applied by `MaterialApp`; follows the OS while settings load.
final themeModeProvider = Provider<ThemeMode>((ref) {
  final settings = ref.watch(appSettingsProvider).valueOrNull;
  return (settings?.appThemeMode ?? AppThemeMode.system).themeMode;
});

final settingsControllerProvider = Provider<SettingsController>((ref) {
  return SettingsController(ref, ref.watch(settingsRepositoryProvider));
});

class SettingsController {
  final Ref _ref;
  final SettingsRepository _repository;

  SettingsController(this._ref, this._repository);

  /// Logs a typed write failure. Cancellation thrown by the repository
  /// is not caught here, so it propagates to the caller untouched.
  void _record(Either<Failure, void> result) {
    result.fold(
      (failure) => appLogger.d('Settings update failed: ${failure.message}'),
      (_) {},
    );
  }

  Future<void> toggleYoutubeSource(bool enabled) async {
    _record(await _repository.setEnableYoutubeSource(enabled));
  }

  Future<void> setAudioQuality(AudioQuality quality) async {
    _record(await _repository.setPreferredAudioQuality(quality));
  }

  Future<void> setCacheLimitMb(int mb) async {
    final bytes = mb * 1024 * 1024;
    _record(await _repository.setMaxCacheSizeBytes(bytes));
  }

  Future<void> toggleAutoCache(bool enabled) async {
    _record(await _repository.setAutoCacheEnabled(enabled));
  }

  Future<void> toggleWifiOnly(bool enabled) async {
    _record(await _repository.setWifiOnlyDownload(enabled));
  }

  Future<void> toggleResumeOnStartup(bool enabled) async {
    _record(await _repository.setResumeOnStartup(enabled));
  }

  Future<void> toggleAudioFocusPause(bool enabled) async {
    _record(await _repository.setAudioFocusPause(enabled));
  }

  Future<void> setCrossfade(int seconds) async {
    _record(await _repository.setCrossfadeSeconds(seconds));
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    _record(await _repository.setAppThemeMode(mode));
  }

  Future<void> setAppLanguageMode(AppLanguageMode mode) async {
    _record(await _repository.setAppLanguageMode(mode));
  }

  Future<void> clearCache() async {
    final cacheManager = _ref.read(cacheManagerProvider);
    final trackRepo = _ref.read(trackRepositoryProvider);

    final result = await trackRepo.getAllCachedTracks();
    await result.fold(
      (failure) async {},
      (tracks) async {
        for (final track in tracks) {
          if (!track.isPinned) {
            await cacheManager.removeTrackFromCache(track);
          }
        }
        _ref.invalidate(downloadedTracksProvider);
      },
    );
  }
}
