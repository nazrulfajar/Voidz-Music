/// Aggregate download-cache usage shown by Settings and Library.
class CacheStats {
  const CacheStats({
    required this.totalCachedTracks,
    required this.totalCacheSizeBytes,
    required this.maxCacheSizeBytes,
    required this.usagePercentage,
    required this.pinnedTrackIds,
    this.oldestCacheEntry,
  });

  final int totalCachedTracks;
  final int totalCacheSizeBytes;
  final int maxCacheSizeBytes;
  final double usagePercentage;
  final List<String> pinnedTrackIds;
  final DateTime? oldestCacheEntry;

  bool get isNearLimit => usagePercentage >= 0.9;
  bool get isOverLimit => totalCacheSizeBytes > maxCacheSizeBytes;
}
