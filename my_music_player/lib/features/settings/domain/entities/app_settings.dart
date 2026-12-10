import '../../../../core/constants/enums.dart';

/// Immutable domain snapshot of the user-facing app settings.
///
/// Hidden persistence fields ([AppSettingsModel]-only state such as the
/// legacy backend URL, schema version, and cache-migration marker) are
/// deliberately absent: the data layer loads the stored row and patches
/// one field at a time inside a single transaction, so state the domain
/// does not know about is never reset by a settings write.
class AppSettings {
  final bool enableYoutubeSource;
  final AudioQuality preferredAudioQuality;
  final int maxCacheSizeBytes;
  final bool autoCacheEnabled;
  final bool wifiOnlyDownload;
  final bool resumeOnStartup;
  final bool audioFocusPause;
  final int crossfadeSeconds;
  final AppThemeMode appThemeMode;
  final AppLanguageMode appLanguageMode;

  const AppSettings({
    this.enableYoutubeSource = true,
    this.preferredAudioQuality = AudioQuality.medium,
    this.maxCacheSizeBytes = 1073741824,
    this.autoCacheEnabled = true,
    this.wifiOnlyDownload = false,
    this.resumeOnStartup = true,
    this.audioFocusPause = true,
    this.crossfadeSeconds = 0,
    this.appThemeMode = AppThemeMode.system,
    this.appLanguageMode = AppLanguageMode.system,
  });
}
