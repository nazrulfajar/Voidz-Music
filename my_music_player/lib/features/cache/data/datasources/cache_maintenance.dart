import 'dart:io';

import 'package:isar/isar.dart';

import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/cache_dir_helper.dart';
import '../../../../shared/data/models/track_model.dart';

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
