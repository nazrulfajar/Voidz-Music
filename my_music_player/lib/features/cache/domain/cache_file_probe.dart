/// File operations the cache domain needs from the platform.
///
/// The domain only describes *what* it needs (does the file exist, how big is
/// it, delete it); the data layer decides *how* with `dart:io`. This keeps the
/// domain free of platform imports and lets tests inject an in-memory probe.
abstract interface class CacheFileProbe {
  /// Whether a file exists at [path].
  Future<bool> exists(String path);

  /// Size in bytes of the file at [path].
  Future<int> length(String path);

  /// Deletes the file at [path].
  Future<void> delete(String path);
}
