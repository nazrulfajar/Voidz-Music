import 'dart:io';

import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/cache_dir_helper.dart';
import '../../../../shared/data/models/track_model.dart';
import '../../../settings/data/models/app_settings_model.dart';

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
            } catch (_) {
              // Keep the old file when neither move nor copy works.
            }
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
        if (path != null && path.isNotEmpty) {
          referenced.add(cacheFileBaseName(path));
        }
      }
    }
    final fileNames = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) fileNames.add(cacheFileBaseName(entity.path));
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
