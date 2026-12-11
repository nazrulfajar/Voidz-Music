// Temporary forwarding: the single read-only cache-stats provider
// identity is owned by shared/providers and bound by the composition
// root to the cache-owned GetCacheStats loader. This re-export keeps
// the identity (and manual fixture overrides) working at this legacy
// path until callers migrate.
export '../../../../shared/providers/cache_stats_provider.dart'
    show cacheStatsProvider;
