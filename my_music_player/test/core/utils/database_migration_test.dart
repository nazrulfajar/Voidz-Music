import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/utils/database_migration.dart';

void main() {
  group('ensureSchemaVersion', () {
    test('a pre-versioning database runs the baseline step and gets marked',
        () async {
      final steps = <String>[];

      final version = await ensureSchemaVersion(
        storedVersion: null,
        migrate: (from, to) async => steps.add('$from->$to'),
      );

      expect(version, kCurrentSchemaVersion);
      expect(steps, ['0->1']);
    });

    test('a current database does not migrate', () async {
      final steps = <String>[];

      final version = await ensureSchemaVersion(
        storedVersion: kCurrentSchemaVersion,
        migrate: (from, to) async => steps.add('$from->$to'),
      );

      expect(version, kCurrentSchemaVersion);
      expect(steps, isEmpty);
    });

    test('several pending versions run in order', () async {
      final steps = <String>[];

      final version = await ensureSchemaVersion(
        storedVersion: 0,
        targetVersion: 3,
        migrate: (from, to) async => steps.add('$from->$to'),
      );

      expect(version, 3);
      expect(steps, ['0->1', '1->2', '2->3']);
    });

    test('a failed migration propagates and stops the chain', () async {
      final steps = <String>[];

      await expectLater(
        ensureSchemaVersion(
          storedVersion: 0,
          targetVersion: 3,
          migrate: (from, to) async {
            steps.add('$from->$to');
            if (to == 2) throw StateError('broken migration');
          },
        ),
        throwsA(isA<StateError>()),
      );

      expect(steps, ['0->1', '1->2']);
    });
  });
}
