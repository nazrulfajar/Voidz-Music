import 'package:isar/isar.dart';

import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/database_migration.dart';
import 'models/app_settings_model.dart';

/// Applies pending schema migrations to [isar] and persists the new version.
///
/// The version lives in [AppSettingsModel.schemaVersion]; a database opened
/// before versioning existed has no row/version and is treated as v0, then
/// marked as v1. This function is the single entry point for future
/// structural migrations.
Future<void> migrateDatabaseSchema(Isar isar) async {
  final settings = await isar.appSettingsModels.get(1);
  final stored = settings?.schemaVersion;

  final resolved = await ensureSchemaVersion(
    storedVersion: stored,
    migrate: (from, to) async {
      // v1 is the baseline: pre-versioning databases already have this
      // layout, so there is nothing to rewrite yet. Future migrations add a
      // case per version here.
      appLogger.d('Database schema migration $from -> $to');
    },
  );

  if (resolved == stored) return;
  await isar.writeTxn(() async {
    final row = await isar.appSettingsModels.get(1) ?? AppSettingsModel();
    row.schemaVersion = resolved;
    await isar.appSettingsModels.put(row);
  });
}
