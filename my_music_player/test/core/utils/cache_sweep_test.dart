import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/utils/cache_dir_helper.dart';

void main() {
  group('planOrphanCacheSweep', () {
    List<String> plan({
      required List<String> files,
      Set<String> referenced = const {},
      Set<String> known = const {},
    }) {
      return planOrphanCacheSweep(
        fileNames: files,
        referencedFileNames: referenced,
        knownSourceIds: known,
      );
    }

    test('removes managed files that no track owns', () {
      expect(
        plan(files: [
          'abc_high_opus.opus',
          'abc_thumb_w600.jpg',
          'abc_medium_aac.aac.part',
        ]),
        [
          'abc_high_opus.opus',
          'abc_thumb_w600.jpg',
          'abc_medium_aac.aac.part',
        ],
      );
    });

    test('keeps files referenced by the database', () {
      expect(
        plan(
          files: ['abc_high_opus.opus', 'abc_thumb_w600.jpg'],
          referenced: {'abc_high_opus.opus', 'abc_thumb_w600.jpg'},
        ),
        isEmpty,
      );
    });

    test('keeps files that belong to a known source id', () {
      expect(
        plan(
          files: ['abc_high_opus.opus', 'abc_thumb.jpg', 'abc_opus.opus'],
          known: {'abc'},
        ),
        isEmpty,
      );
    });

    test('keeps unrelated or legacy-looking files', () {
      expect(
        plan(files: [
          'notes.txt',
          'backup.mp3',
          'abc_high_opus.opus.bak',
          'song.opus',
        ]),
        isEmpty,
      );
    });

    test('matches a source id with underscores conservatively', () {
      // A known id that is only a prefix keeps the file.
      expect(
        plan(files: ['ab_cd_high_opus.opus'], known: {'ab'}),
        isEmpty,
      );
      // The full id owns it too.
      expect(
        plan(files: ['ab_cd_high_opus.opus'], known: {'ab_cd'}),
        isEmpty,
      );
    });
  });
}
