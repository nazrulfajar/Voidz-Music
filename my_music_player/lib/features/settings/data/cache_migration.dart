import 'dart:io';

import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/utils/app_logger.dart';
import '../../../../shared/data/models/track_model.dart';
import 'models/app_settings_model.dart';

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
          } catch (e) {
            appLogger.d('Cache migration rename failed for $name: $e');
            try {
              await f.copy(newPath);
              await f.delete();
            } catch (copyError) {
              // Keep the old file when neither move nor copy works.
              appLogger.d(
                  'Cache migration copy/delete failed for $name: $copyError');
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
