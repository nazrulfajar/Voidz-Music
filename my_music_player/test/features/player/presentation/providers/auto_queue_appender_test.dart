import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/network/up_next_track.dart';
import 'package:my_music_player/features/player/presentation/providers/auto_queue_appender.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import 'fakes.dart';

class _UpNextApi extends FakeApiService {
  List<UpNextTrack> response = [];

  @override
  Future<List<UpNextTrack>> getUpNext(String videoId) async => response;
}

Map<String, dynamic> _json(String id) => {
      'source_id': id,
      'title': 'Track $id',
      'duration_ms': 1000,
      'source': 'youtube',
    };

void main() {
  late _UpNextApi api;
  late AutoQueueAppender appender;

  setUp(() {
    api = _UpNextApi();
    appender = AutoQueueAppender(apiService: api);
  });

  test('a stale session drops the fetched tracks', () async {
    api.response = [UpNextTrack.fromJson(_json('a'))];
    var appended = 0;

    final result = await appender.appendNext(
      seedSourceId: 'seed',
      existingIds: () => <String>{},
      isStale: () => true,
      appendAuto: (tracks) {
        appended = tracks.length;
        return tracks.length;
      },
      onQueueChanged: () {},
    );

    expect(result, isFalse);
    expect(appended, 0);
  });

  test('dedups queued ids and caps at ten tracks', () async {
    api.response = [
      for (var i = 0; i < 12; i++) UpNextTrack.fromJson(_json('t$i')),
    ];
    List<Track>? appended;
    var changed = 0;

    final result = await appender.appendNext(
      seedSourceId: 'seed',
      existingIds: () => {'t0'},
      isStale: () => false,
      appendAuto: (tracks) {
        appended = tracks;
        return tracks.length;
      },
      onQueueChanged: () => changed++,
    );

    expect(result, isTrue);
    expect(
      appended!.map((t) => t.sourceId),
      [for (var i = 1; i <= 10; i++) 't$i'],
    );
    expect(changed, 1);
  });
}
