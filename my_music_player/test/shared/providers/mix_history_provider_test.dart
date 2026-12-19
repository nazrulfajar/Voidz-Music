import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:my_music_player/features/library/data/mix_history_reader.dart';
import 'package:my_music_player/features/library/data/models/play_history_model.dart';
import 'package:my_music_player/shared/providers/mix_history_provider.dart';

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
  var instance = 0;
  late Directory directory;
  late Isar isar;

  setUpAll(() async {
    await Isar.initializeIsarCore(
      libraries: {Abi.current(): _isarLibraryPath()},
    );
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('mix_history_');
    isar = await Isar.open(
      [PlayHistoryModelSchema],
      directory: directory.path,
      name: 'mix_${instance++}',
      maxSizeMiB: 64,
    );
  });

  tearDown(() async {
    if (isar.isOpen) await isar.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });

  Future<void> seed(String sourceId, DateTime playedAt) async {
    await isar.writeTxn(() async {
      await isar.playHistoryModels.put(
        PlayHistoryModel()
          ..trackSourceId = sourceId
          ..playedAt = playedAt,
      );
    });
  }

  ProviderContainer container({Isar? database}) {
    final container = ProviderContainer(
      overrides: [
        mixHistoryProvider
            .overrideWith((ref) => readMixHistory(database ?? isar))
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('returns events from the last 30 days, newest first', () async {
    final now = DateTime.now();
    await seed('recent', now.subtract(const Duration(days: 1)));
    await seed('old', now.subtract(const Duration(days: 31)));
    await seed('middle', now.subtract(const Duration(days: 10)));
    await seed('newest', now.subtract(const Duration(hours: 1)));

    final events = await container().read(mixHistoryProvider.future);

    expect(
      events.map((event) => event.sourceId).toList(),
      ['newest', 'recent', 'middle'],
    );
    for (final event in events) {
      expect(
          now.difference(event.playedAt), lessThan(const Duration(days: 30)));
    }
  });

  test('caps the window at 1000 newest events', () async {
    final now = DateTime.now();
    await isar.writeTxn(() async {
      for (var i = 0; i < 1005; i++) {
        await isar.playHistoryModels.put(
          PlayHistoryModel()
            ..trackSourceId = 't$i'
            ..playedAt = now.subtract(Duration(minutes: i + 1)),
        );
      }
    });

    final events = await container().read(mixHistoryProvider.future);

    expect(events, hasLength(1000));
    expect(events.first.sourceId, 't0');
    expect(events.last.sourceId, 't999');
  });

  test('returns an empty list when the database is closed', () async {
    final closed = await Isar.open(
      [PlayHistoryModelSchema],
      directory: directory.path,
      name: 'closed_${instance++}',
      maxSizeMiB: 64,
    );
    await closed.close();

    final events =
        await container(database: closed).read(mixHistoryProvider.future);

    expect(events, isEmpty);
  });

  test('returns an empty list when no database is wired', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final events = await container.read(mixHistoryProvider.future);

    expect(events, isEmpty);
  });
}
