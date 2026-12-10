import 'dart:io';

import '../../domain/cache_file_probe.dart';

/// [CacheFileProbe] backed by the real file system.
class LocalCacheFileProbe implements CacheFileProbe {
  const LocalCacheFileProbe();

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<int> length(String path) => File(path).length();

  @override
  Future<void> delete(String path) => File(path).delete();
}
