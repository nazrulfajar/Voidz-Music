/// Single source of truth untuk cache guard — dipakai hanya di player_controller.
/// cache_download_service TIDAK lagi cek wifiOnly — serahkan ke policy ini.
/// Platform connectivity is reduced to [isUnmetered] by the caller.
class CachePolicy {
  bool shouldAllowDownload({
    required bool autoCacheEnabled,
    required bool wifiOnly,
    required bool isUnmetered,
  }) {
    if (!autoCacheEnabled) return false;
    if (!wifiOnly) return true;
    return isUnmetered;
  }

  /// Premium: jika cachedQuality lebih tinggi dari pref, jangan overwrite — stream low saja
  bool shouldSkipDueToHigherQuality({
    required String? cachedQuality,
    required String prefQuality,
  }) {
    int idx(String? q) {
      if (q == 'high') return 2;
      if (q == 'medium') return 1;
      return 0;
    }

    return cachedQuality != null && idx(cachedQuality) > idx(prefQuality);
  }

  bool shouldUpgradeCache({
    required String? cachedQuality,
    required String prefQuality,
  }) {
    int idx(String? q) {
      if (q == 'high') return 2;
      if (q == 'medium') return 1;
      return 0;
    }

    return cachedQuality != null && idx(prefQuality) > idx(cachedQuality);
  }
}
