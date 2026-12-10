import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/track_repository_provider.dart';
import '../../settings/presentation/providers/settings_provider.dart';
import '../data/datasources/cache_download_service.dart';
import '../data/datasources/local_cache_file_probe.dart';
import '../domain/cache_file_probe.dart';
import '../domain/usecases/cache_manager.dart';

/// Dependency-injection surface for the cache feature.
final cacheFileProbeProvider = Provider<CacheFileProbe>((ref) {
  return const LocalCacheFileProbe();
});

final cacheDownloadServiceProvider = Provider<CacheDownloadService>((ref) {
  final service = CacheDownloadService(ref);
  ref.onDispose(service.dispose);
  return service;
});

final cacheManagerProvider = Provider<CacheManager>((ref) {
  final repo = ref.read(trackRepositoryProvider);
  return CacheManager(
    repo,
    maxCacheSizeBytes: () =>
        ref.read(appSettingsProvider).value?.maxCacheSizeBytes ??
        defaultMaxCacheSizeBytes,
    fileProbe: ref.read(cacheFileProbeProvider),
  );
});
