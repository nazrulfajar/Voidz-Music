import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/errors/repository_guard.dart';
import '../../../../core/providers/isar_provider.dart';
import '../models/app_settings_model.dart';

/// Owns every Isar read/write of the singleton [AppSettingsModel] row.
///
/// Presentation watches the stream and asks the controller to mutate; it
/// never opens the database itself.
class SettingsRepository {
  SettingsRepository(this._isar);

  final Isar _isar;

  Stream<AppSettingsModel> watch() => _isar.appSettingsModels
      .watchObject(1, fireImmediately: true)
      .map((settings) => settings ?? AppSettingsModel());

  Future<Either<Failure, void>> update(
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
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(isarProvider));
});
