import 'package:isar/isar.dart';
import 'package:my_music_player/core/constants/enums.dart';

import '../../domain/entities/app_settings.dart';

part 'app_settings_model.g.dart';

/// Mutable Isar row. Implementing AppSettings only lets existing test
/// overrides keep emitting model streams where the provider now
/// publishes the immutable snapshot; production reads still map the
/// row to an explicit AppSettings snapshot in the repository.
/// shortcut: the model stays mutable for Isar/fixtures; drop this
/// clause once overrides emit AppSettings directly.
@collection
class AppSettingsModel implements AppSettings {
  Id id = 1; // Singleton

  String backendBaseUrl = ''; // Legacy serverless; tidak dipakai

  @override
  bool enableYoutubeSource = true;

  @enumerated
  @override
  AudioQuality preferredAudioQuality = AudioQuality.medium;

  @override
  int maxCacheSizeBytes = 1073741824; // 1GB default

  @override
  bool autoCacheEnabled = true;

  @override
  bool wifiOnlyDownload = false;

  @override
  bool resumeOnStartup = true;

  @override
  bool audioFocusPause = true;

  @override
  int crossfadeSeconds = 0; // 0 gapless, 2/4/6/8/12 premium crossfade

  // Migration helper: track if cache has been migrated to new location
  bool cacheMigratedToSupportDir = false;

  /// Persisted as an ordinal. Isar's generated deserializer falls back to the
  /// first enum value ([AppThemeMode.system]) for unknown ordinals.
  @enumerated
  @override
  AppThemeMode appThemeMode = AppThemeMode.system;

  /// Persisted as an ordinal. Isar's generated deserializer falls back to the
  /// first enum value ([AppLanguageMode.system]) for unknown ordinals.
  @enumerated
  @override
  AppLanguageMode appLanguageMode = AppLanguageMode.system;

  /// On-disk schema version used by startup migrations.
  ///
  /// 0 means the row predates versioning; startup marks it as
  /// [kCurrentSchemaVersion] after running pending migrations.
  int schemaVersion = 0;
}
