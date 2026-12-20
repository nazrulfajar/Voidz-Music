import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/repository_guard.dart';
import 'package:my_music_player/features/library/data/models/playlist_model.dart';
import 'package:my_music_player/features/library/data/models/playlist_track_model.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/shared/data/models/track_model.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

Directory _packageRoot(String name) {
  final config = File('.dart_tool/package_config.json');
  final json = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
  final packages =
      (json['packages'] as List<dynamic>).cast<Map<String, dynamic>>();
  for (final entry in packages) {
    if (entry['name'] != name) continue;
    final uri = entry['rootUri'] as String;
    if (uri.startsWith('file://')) return Directory.fromUri(Uri.parse(uri));
    return Directory(
      '${config.parent.parent.path}${Platform.pathSeparator}$uri',
    );
  }
  throw StateError('package $name not found');
}

String _isarLibraryPath() {
  final root = _packageRoot('isar_flutter_libs');
  final relative = switch (Platform.operatingSystem) {
    'windows' => ['windows', 'isar.dll'],
    'linux' => ['linux', 'libisar.so'],
    'macos' => ['macos', 'libisar.dylib'],
    _ => throw UnsupportedError(
        'Isar test library missing for ${Platform.operatingSystem}',
      ),
  };
  return [root.path, ...relative].join(Platform.pathSeparator);
}

void main() {
  final now = DateTime(2026, 12, 20, 12);
  var instance = 0;
  late Directory directory;
  late Isar isar;
  late PlaylistRepositoryImpl repository;

  setUpAll(() async {
    await Isar.initializeIsarCore(
      libraries: {Abi.current(): _isarLibraryPath()},
    );
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('playlist_add_');
    isar = await Isar.open(
      [PlaylistModelSchema, PlaylistTrackModelSchema, TrackModelSchema],
      directory: directory.path,
      name: 'playlist_${instance++}',
      maxSizeMiB: 64,
    );
    repository = PlaylistRepositoryImpl(isar);
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });

  Track track(String id) => Track(
        sourceId: id,
        title: 'Track $id',
        artist: 'Artist $id',
        durationMs: 1000,
        source: TrackSource.youtube,
      );

  Future<void> seedTracks(List<String> ids) async {
    await isar.writeTxn(() async {
      await isar.trackModels.putAll([
        for (final id in ids)
          TrackModel()
            ..sourceId = id
            ..title = 'Track $id'
            ..artist = 'Artist $id'
            ..durationMs = 1000
            ..source = TrackSource.youtube
            ..createdAt = now
            ..updatedAt = now,
      ]);
    });
  }

  Future<int> seedPlaylist({
    String name = 'Roadtrip',
    List<String> trackIds = const [],
  }) async {
    late int id;
    await isar.writeTxn(() async {
      id = await isar.playlistModels.put(
        PlaylistModel()
          ..name = name
          ..createdAt = now
          ..updatedAt = now,
      );
      var order = 0;
      for (final trackId in trackIds) {
        await isar.playlistTrackModels.put(
          PlaylistTrackModel()
            ..playlistId = id
            ..trackSourceId = trackId
            ..orderIndex = order++
            ..addedAt = now,
        );
      }
    });
    return id;
  }

  Future<List<String>> playlistTrackIds(int playlistId) async {
    final tracks = (await repository.getPlaylistTracks(playlistId)).orThrow();
    return tracks.map((track) => track.sourceId).toList();
  }

  test('skips duplicates from the source and destination, keeping order',
      () async {
    await seedTracks(['a', 'b', 'c']);
    final playlistId = await seedPlaylist(trackIds: ['b']);

    final result = (await repository.addTracksToPlaylist(
      playlistId,
      [track('a'), track('b'), track('b'), track('c')],
    ))
        .orThrow();

    expect(result, (added: 2, existed: 1));
    expect(await playlistTrackIds(playlistId), ['b', 'a', 'c']);
  });

  test('repeating the same add reports every track as existing', () async {
    await seedTracks(['a', 'b', 'c']);
    final playlistId = await seedPlaylist(trackIds: ['b']);
    final tracks = [track('a'), track('b'), track('b'), track('c')];
    await repository.addTracksToPlaylist(playlistId, tracks);

    final again =
        (await repository.addTracksToPlaylist(playlistId, tracks)).orThrow();

    expect(again, (added: 0, existed: 3));
    expect(await playlistTrackIds(playlistId), ['b', 'a', 'c']);
  });

  test('an empty source writes nothing', () async {
    final playlistId = await seedPlaylist();

    final result =
        (await repository.addTracksToPlaylist(playlistId, const [])).orThrow();

    expect(result, (added: 0, existed: 0));
    expect(await playlistTrackIds(playlistId), isEmpty);
  });

  test('inserts a missing TrackModel so a never-played track joins', () async {
    // No seedTracks: 'new' has never been played, so it has no TrackModel row.
    final playlistId = await seedPlaylist();

    final result = (await repository.addTracksToPlaylist(
      playlistId,
      [track('new')],
    ))
        .orThrow();

    expect(result, (added: 1, existed: 0));
    expect(await isar.trackModels.count(), 1);
    expect(await playlistTrackIds(playlistId), ['new']);
  });

  test('keeps the metadata of a TrackModel that already exists', () async {
    await isar.writeTxn(() async {
      await isar.trackModels.put(
        TrackModel()
          ..sourceId = 'a'
          ..title = 'Stored title'
          ..artist = 'Stored artist'
          ..durationMs = 1000
          ..source = TrackSource.youtube
          ..playCount = 7
          ..createdAt = now
          ..updatedAt = now,
      );
    });
    final playlistId = await seedPlaylist();

    await repository.addTracksToPlaylist(playlistId, [
      const Track(
        sourceId: 'a',
        title: 'Incoming title',
        artist: 'Incoming artist',
        durationMs: 5000,
        source: TrackSource.youtube,
      ),
    ]);

    final stored =
        (await isar.trackModels.filter().sourceIdEqualTo('a').findFirst())!;
    expect(stored.title, 'Stored title');
    expect(stored.artist, 'Stored artist');
    expect(stored.durationMs, 1000);
    expect(stored.playCount, 7);
    expect(await isar.trackModels.count(), 1);
  });

  test('rejects an unknown playlist id without writing', () async {
    final result = await repository.addTracksToPlaylist(999, [track('a')]);

    expect(result.isLeft(), isTrue);
    expect(await isar.playlistTrackModels.count(), 0);
    expect(await isar.trackModels.count(), 0);
  });

  test('concurrent double submit adds a track once', () async {
    await seedTracks(['a']);
    final playlistId = await seedPlaylist();

    final results = await Future.wait([
      repository.addTracksToPlaylist(playlistId, [track('a')]),
      repository.addTracksToPlaylist(playlistId, [track('a')]),
    ]);
    final added = results
        .map((result) => result.orThrow().added)
        .fold<int>(0, (sum, value) => sum + value);

    expect(added, 1);
    expect(await playlistTrackIds(playlistId), ['a']);
  });
}
