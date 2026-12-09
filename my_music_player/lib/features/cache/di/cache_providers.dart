import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/di/player_providers.dart';
import '../../settings/presentation/providers/settings_provider.dart';
import '../data/datasources/cache_download_service.dart';
import '../domain/usecases/cache_manager.dart';

/// Dependency-injection surface for the cache feature.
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
  );
});
