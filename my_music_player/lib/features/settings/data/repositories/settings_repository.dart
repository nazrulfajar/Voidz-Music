import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';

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

  Future<void> update(void Function(AppSettingsModel settings) change) async {
    await _isar.writeTxn(() async {
      final settings =
          await _isar.appSettingsModels.get(1) ?? AppSettingsModel();
      change(settings);
      await _isar.appSettingsModels.put(settings);
    });
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(isarProvider));
});
