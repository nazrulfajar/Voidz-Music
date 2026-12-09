import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Returns the premium cache directory: SupportDir/audio (excluded from backup)
/// Falls back to Documents/music_cache for migration.
Future<Directory> getCacheDir() async {
  try {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory('${supportDir.path}/audio');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  } catch (_) {
    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docDir.path}/music_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}

/// Sanitizes a source id so it can never contain a path separator or a
/// character that is invalid in a file name.
String sanitizeCacheFileStem(String value) {
  final sanitized = value.replaceAll(RegExp(r'[\\/:*?"<>|\s]'), '_');
  return sanitized.isEmpty ? 'track' : sanitized;
}

/// Builds format- and quality-aware filename so one quality never overwrites
/// another before its replacement is verified.
///
/// e.g., `abc123_high_opus.opus`, `abc123_medium_aac.aac`
String buildCacheFileName(
  String sourceId,
  String? audioFormat,
  String? extOverride, {
  String? quality,
}) {
  final stem = sanitizeCacheFileStem(sourceId);
  final fmt = (audioFormat ?? 'opus').toLowerCase();
  final ext = (extOverride ?? fmt).toLowerCase();
  final qualityPart = quality == null || quality.isEmpty ? '' : '${quality}_';
  return '${stem}_$qualityPart$fmt.$ext';
}

/// Start offset of a `Content-Range: bytes start-end/total` header, or null.
int? contentRangeStart(String? header) {
  if (header == null) return null;
  final match = RegExp(r'bytes\s+(\d+)-').firstMatch(header);
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// Total size of a `Content-Range: bytes start-end/total` header, or null.
int? contentRangeTotal(String? header) {
  if (header == null) return null;
  final slash = header.lastIndexOf('/');
  if (slash == -1) return null;
  return int.tryParse(header.substring(slash + 1).trim());
}

/// Builds thumbnail filename — consistent across download service & player
String buildThumbFileName(String sourceId, String? thumbnailUrl) {
  if (thumbnailUrl == null) return '${sourceId}_thumb.jpg';
  final urlWithoutQuery = thumbnailUrl.split('?').first;
  String thumbExt = 'jpg';
  if (urlWithoutQuery.contains('.')) {
    final ext = urlWithoutQuery.split('.').last.toLowerCase();
    if (ext.length <= 4 && !ext.contains('-') && !ext.contains('/')) {
      thumbExt = ext;
    }
  }
  return '${sourceId}_thumb.$thumbExt';
}

/// Premium threshold: <100KB dianggap corrupt (naik dari 50KB)
bool isCorruptFileSize(int bytes) => bytes < 100000;
bool isExistingFileCorruptSync(File f) {
  try {
    if (!f.existsSync()) return true;
    return f.lengthSync() < 100000;
  } catch (_) {
    return true;
  }
}

/// Legacy path helper — hanya untuk migrasi/cleanup, jangan pakai untuk file baru
Future<String> buildLegacyCachePath(String sourceId, String ext) async {
  final docDir = await getApplicationDocumentsDirectory();
  return '${docDir.path}/music_cache/$sourceId.$ext';
}

/// Last path segment, used to match cache files against database rows.
String cacheFileBaseName(String path) => path.split(RegExp(r'[/\\]')).last;

/// Names this app itself writes into the cache directory.
///
/// Anything that does not match is never swept.
final RegExp _managedCacheName = RegExp(
  r'^.+_(?:(?:low|medium|high)_)?'
  r'(?:opus|aac|mp3|m4a|webm|ogg|flac|mp4)\.'
  r'(?:opus|aac|mp3|m4a|webm|ogg|flac|mp4)$'
  r'|^.+_thumb(?:_w\d+)?\.(?:jpg|jpeg|png|webp)$',
  caseSensitive: false,
);

/// Plans which cache files are orphans (no database owner).
///
/// Conservative by design: a file is only returned when its name follows the
/// app's own cache naming AND no [knownSourceIds] entry owns it AND the
/// database does not reference it. Everything else is kept.
List<String> planOrphanCacheSweep({
  required Iterable<String> fileNames,
  required Set<String> referencedFileNames,
  required Set<String> knownSourceIds,
}) {
  final lowerIds = knownSourceIds.map((id) => id.toLowerCase()).toList();
  final orphans = <String>[];
  for (final name in fileNames) {
    if (referencedFileNames.contains(name)) continue;
    final lower = name.toLowerCase();
    final withoutPart =
        lower.endsWith('.part') ? lower.substring(0, lower.length - 5) : lower;
    if (!_managedCacheName.hasMatch(withoutPart)) continue;
    final owned = lowerIds.any((id) =>
        withoutPart == id ||
        withoutPart.startsWith('${id}_') ||
        withoutPart.startsWith('$id.'));
    if (owned) continue;
    orphans.add(name);
  }
  return orphans;
}
