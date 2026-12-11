import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../shared/providers/app_settings_provider.dart';
import '../../../../shared/providers/cache_maintenance_provider.dart';
import '../../../../shared/providers/cache_revision_provider.dart';
import '../../di/settings_providers.dart';
import '../../domain/repositories/settings_repository.dart';

// Temporary forwarding: the single read-only settings provider
// identity is owned by shared/providers and bound by the composition
// root to the one typed repository watch stream. This re-export
// keeps the identity available at this legacy path (Cache/Player
// consumers) until they migrate in the next wave; the write
// controller below stays private to this feature.
export '../../../../shared/providers/app_settings_provider.dart'
    show appSettingsProvider;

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

  /// Clears every unpinned cached track through the shared typed
  /// cache-maintenance contract.
  ///
  /// Pinned tracks and local files are preserved by the manager, and
  /// every eligible track is attempted even when an earlier removal
  /// fails. The first typed [Failure] is returned unchanged instead of
  /// a false success; a failed clear does not refresh the downloaded
  /// list. Cancellation thrown by the repository propagates untouched.
  Future<Either<Failure, void>> clearCache() async {
    final result =
        await _ref.read(cacheMaintenanceProvider).clearUnpinnedCache();
    _record(result);
    result.fold(
      (_) {},
      (_) => _ref.read(cacheRevisionProvider.notifier).state++,
    );
    return result;
  }
}
