import 'package:isar/isar.dart';

import '../../features/settings/data/models/app_settings_model.dart';
import 'app_logger.dart';

/// Current on-disk database schema version.
///
/// Version 1 is the baseline: databases created before versioning have the
/// same layout and are simply marked as v1 on first start.
const int kCurrentSchemaVersion = 1;

/// Runs every migration step from [storedVersion] (null = pre-versioning
/// database) up to [targetVersion] and returns the version to persist.
///
/// Steps run in order and stop at the first failure, so a broken migration
/// never marks the database as upgraded.
Future<int> ensureSchemaVersion({
  required int? storedVersion,
  required Future<void> Function(int from, int to) migrate,
  int targetVersion = kCurrentSchemaVersion,
}) async {
  var current = storedVersion ?? 0;
  if (current >= targetVersion) return current;

  for (var next = current + 1; next <= targetVersion; next++) {
    await migrate(current, next);
    current = next;
  }
  return current;
}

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
