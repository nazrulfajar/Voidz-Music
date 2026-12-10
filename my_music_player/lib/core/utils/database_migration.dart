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
