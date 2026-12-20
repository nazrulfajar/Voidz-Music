import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/cache_stats.dart';

/// The single provider identity for the read-only [CacheStats]
/// snapshot.
///
/// Unbound by default, like `trackRepositoryProvider`: the
/// composition root overrides it bound to the cache-owned
/// `GetCacheStats` loader, so readers see the identical snapshot
/// with no second load. The loader keeps the live settings quota
/// and the file probe; a typed failure surfaces as `AsyncError`
/// and cancellation propagates untouched.
final cacheStatsProvider = FutureProvider<CacheStats>((ref) {
  throw UnimplementedError(
    'cacheStatsProvider must be overridden in the composition root',
  );
}, retry: (retryCount, error) => null);
