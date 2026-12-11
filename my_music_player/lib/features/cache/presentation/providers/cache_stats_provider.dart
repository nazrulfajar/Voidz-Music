import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/repository_guard.dart';
import '../../../../shared/providers/app_settings_provider.dart';
import '../../../../shared/providers/track_repository_provider.dart';
import '../../di/cache_providers.dart';
import '../../domain/entities/cache_stats.dart';
import '../../domain/usecases/cache_manager.dart';
import '../../domain/usecases/get_cache_stats.dart';

/// Cache usage for the storage rows. Reads only domain repositories and the
/// settings stream; no Isar query lives in presentation.
final cacheStatsProvider = FutureProvider<CacheStats>((ref) async {
  final trackRepository = ref.watch(trackRepositoryProvider);
  int maxCacheSizeBytes() =>
      ref.read(appSettingsProvider).value?.maxCacheSizeBytes ??
      defaultMaxCacheSizeBytes;
  return (await GetCacheStats(
    trackRepository,
    maxCacheSizeBytes: maxCacheSizeBytes,
    fileProbe: ref.read(cacheFileProbeProvider),
  )())
      .orThrow();
});
