import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/features/player/data/repositories/queue_repository.dart';

void main() {
  group('QueueRepository without a database', () {
    late QueueRepository repository;

    setUp(() {
      repository = QueueRepository(null);
    });

    test('reads degrade to empty results instead of throwing', () async {
      final state = await repository.getState();
      final items = await repository.getItems();

      expect(state.isRight(), isTrue);
      expect(state.getOrElse(() => throw StateError('left')), isNull);
      expect(items.isRight(), isTrue);
      expect(items.getOrElse(() => throw StateError('left')), isEmpty);
    });

    test('writes are no-ops that report success', () async {
      expect((await repository.clear()).isRight(), isTrue);
    });
  });
}
