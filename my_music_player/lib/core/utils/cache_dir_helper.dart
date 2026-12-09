import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:isar/isar.dart';
import 'app_logger.dart';
import '../../features/settings/data/models/app_settings_model.dart';
import '../../features/player/data/models/track_model.dart';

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

/// Migrates old Documents/music_cache files to new Support/audio
Future<void> migrateCacheIfNeeded(Isar isar) async {
  try {
    final settings = await isar.appSettingsModels.get(1);
    if (settings?.cacheMigratedToSupportDir == true) return;

    final docDir = await getApplicationDocumentsDirectory();
    final supportDir = await getApplicationSupportDirectory();
    final oldDir = Directory('${docDir.path}/music_cache');
    final newDir = Directory('${supportDir.path}/audio');

    if (!await oldDir.exists()) {
      // No old cache, just mark migrated
      await isar.writeTxn(() async {
        var s = await isar.appSettingsModels.get(1);
        s ??= AppSettingsModel();
        s.cacheMigratedToSupportDir = true;
        await isar.appSettingsModels.put(s);
      });
      return;
    }

    if (!await newDir.exists()) {
      await newDir.create(recursive: true);
    }

    final files = await oldDir.list().toList();
    for (final f in files) {
      if (f is File) {
        final name = f.path.split('/').last.split('\\').last;
        final newPath = '${newDir.path}/$name';
        final newFile = File(newPath);
        if (!await newFile.exists()) {
          try {
            await f.rename(newPath);
          } catch (_) {
            try {
              await f.copy(newPath);
              await f.delete();
            } catch (_) {}
          }
        }
      }
    }

    // Update DB localAudioPath / localThumbnailPath
    final tracks =
        await isar.trackModels.where().isCachedEqualTo(true).findAll();
    await isar.writeTxn(() async {
      for (final m in tracks) {
        if (m.localAudioPath != null &&
            m.localAudioPath!.contains('music_cache')) {
          m.localAudioPath = m.localAudioPath!
              .replaceAll('music_cache', 'audio')
              .replaceAll(docDir.path, supportDir.path);
        }
        if (m.localThumbnailPath != null &&
            m.localThumbnailPath!.contains('music_cache')) {
          m.localThumbnailPath = m.localThumbnailPath!
              .replaceAll('music_cache', 'audio')
              .replaceAll(docDir.path, supportDir.path);
        }
        await isar.trackModels.put(m);
      }
      var s = await isar.appSettingsModels.get(1);
      s ??= AppSettingsModel();
      s.cacheMigratedToSupportDir = true;
      await isar.appSettingsModels.put(s);
    });
    appLogger.d('Cache migrated to ${newDir.path}');
  } catch (e) {
    appLogger.d('Cache migration failed (non-fatal): $e');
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

String _baseName(String path) => path.split(RegExp(r'[/\\]')).last;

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

/// Deletes cache files the database no longer references.
///
/// Only this app's managed files are touched; returns the number of removed
/// files and never throws.
Future<int> sweepOrphanCacheFiles(Isar isar) async {
  try {
    final dir = await getCacheDir();
    if (!await dir.exists()) return 0;
    final tracks = await isar.trackModels.where().findAll();
    final referenced = <String>{};
    final knownSourceIds = <String>{};
    for (final track in tracks) {
      knownSourceIds.add(track.sourceId);
      for (final path in [track.localAudioPath, track.localThumbnailPath]) {
        if (path != null && path.isNotEmpty) referenced.add(_baseName(path));
      }
    }
    final fileNames = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) fileNames.add(_baseName(entity.path));
    }
    final orphans = planOrphanCacheSweep(
      fileNames: fileNames,
      referencedFileNames: referenced,
      knownSourceIds: knownSourceIds,
    );
    var removed = 0;
    for (final name in orphans) {
      try {
        await File('${dir.path}${Platform.pathSeparator}$name').delete();
        removed++;
      } catch (_) {
        // Best effort: a locked file is retried on the next startup.
      }
    }
    if (removed > 0) {
      appLogger.d('Cache sweep removed $removed orphan file(s)');
    }
    return removed;
  } catch (e) {
    appLogger.d('Cache sweep failed (non-fatal): $e');
    return 0;
  }
}
