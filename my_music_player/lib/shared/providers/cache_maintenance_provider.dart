import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/repositories/cache_maintenance.dart';

/// The single provider identity for [CacheMaintenance].
///
/// Unbound by default, like `trackRepositoryProvider`: the composition
/// root overrides it to watch the cache feature's one CacheManager
/// (through `cacheManagerProvider`), so external callers use the typed
/// contract against the identical manager instance — no second manager
/// and no cache-feature import. Quota eviction stays on the concrete
/// manager inside the cache feature.
final cacheMaintenanceProvider = Provider<CacheMaintenance>((ref) {
  throw UnimplementedError(
    'cacheMaintenanceProvider must be overridden in the composition root',
  );
});
