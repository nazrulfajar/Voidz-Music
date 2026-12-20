import 'package:dartz/dartz.dart';

import '../../../../core/constants/enums.dart';
import '../../../../core/errors/failures.dart';
import '../../../../shared/domain/entities/app_settings.dart';

/// Domain contract for reading and changing the singleton app settings.
///
/// Every write returns a typed [Failure] instead of throwing; a cancelled
/// operation is rethrown untouched, never wrapped as a failure. Reads
/// follow the same rule per event: load errors arrive as a typed
/// [Failure], while a Dio cancellation is rethrown untouched.
abstract class SettingsRepository {
  Stream<Either<Failure, AppSettings>> watch();

  Future<Either<Failure, void>> setEnableYoutubeSource(bool enabled);
  Future<Either<Failure, void>> setPreferredAudioQuality(
    AudioQuality quality,
  );
  Future<Either<Failure, void>> setMaxCacheSizeBytes(int bytes);
  Future<Either<Failure, void>> setAutoCacheEnabled(bool enabled);
  Future<Either<Failure, void>> setWifiOnlyDownload(bool enabled);
  Future<Either<Failure, void>> setResumeOnStartup(bool enabled);
  Future<Either<Failure, void>> setAudioFocusPause(bool enabled);
  Future<Either<Failure, void>> setCrossfadeSeconds(int seconds);
  Future<Either<Failure, void>> setAppThemeMode(AppThemeMode mode);
  Future<Either<Failure, void>> setAppLanguageMode(AppLanguageMode mode);
}
