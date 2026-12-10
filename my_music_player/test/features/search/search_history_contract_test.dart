import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/errors/repository_guard.dart';
import 'package:my_music_player/features/search/data/models/search_history_model.dart';
import 'package:my_music_player/features/search/data/repositories/search_history_repository_impl.dart';
import 'package:my_music_player/features/search/di/search_providers.dart';
import 'package:my_music_player/features/search/domain/entities/search_history_entry.dart';
import 'package:my_music_player/features/search/domain/repositories/search_history_repository.dart';
import 'package:my_music_player/features/search/presentation/providers/search_provider.dart';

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

class _FakeSearchHistoryRepository implements SearchHistoryRepository {
  _FakeSearchHistoryRepository(this._stream);

  final Stream<Either<Failure, List<SearchHistoryEntry>>> _stream;

  @override
  Stream<Either<Failure, List<SearchHistoryEntry>>> watch() => _stream;

  @override
  Future<Either<Failure, void>> add(String query) async => const Right(null);

  @override
  Future<Either<Failure, void>> delete(int id) async => const Right(null);

  @override
  Future<Either<Failure, void>> clear() async => const Right(null);
}

Future<AsyncValue<dynamic>> _firstHistoryState(
  SearchHistoryRepository repository,
) async {
  final container = ProviderContainer(
    overrides: [
      searchHistoryRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  final subscription = container.listen(
    searchHistoryProvider,
    (_, __) {},
    fireImmediately: true,
  );
  addTearDown(subscription.close);
  await pumpEventQueue();
  return container.read(searchHistoryProvider);
}

void main() {
  test('typed read failure surfaces as Failure at provider seam', () async {
    final state = await _firstHistoryState(
      _FakeSearchHistoryRepository(
        Stream.value(const Left(CacheFailure('read exploded'))),
      ),
    );
    expect(state.error, isA<CacheFailure>());
    expect((state.error! as CacheFailure).message, 'read exploded');
  });

  test('read cancellation is preserved, not wrapped as failure', () async {
    final cancelled = DioException(
      requestOptions: RequestOptions(path: '/history'),
      type: DioExceptionType.cancel,
    );
    final state = await _firstHistoryState(
      _FakeSearchHistoryRepository(Stream.error(cancelled)),
    );
    expect(state.error, same(cancelled));
  });

  group('Isar implementation', () {
    var instance = 0;
    late Directory directory;
    late Isar isar;
    late SearchHistoryRepository repository;

    setUpAll(() async {
      await Isar.initializeIsarCore(
        libraries: {Abi.current(): _isarLibraryPath()},
      );
    });

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('search_history_');
      isar = await Isar.open(
        [SearchHistoryModelSchema],
        directory: directory.path,
        name: 'search_history_${instance++}',
        maxSizeMiB: 64,
      );
      repository = SearchHistoryRepositoryImpl(isar);
    });

    tearDown(() async {
      await isar.close(deleteFromDisk: true);
      await directory.delete(recursive: true);
    });

    Future<List<SearchHistoryEntry>> watchedEntries() async {
      final entries = await repository.watch().first;
      return entries.orThrow();
    }

    test('watch emits typed entries newest first', () async {
      (await repository.add('old')).orThrow();
      (await repository.add('new')).orThrow();

      final entries = await watchedEntries();
      expect(entries.map((e) => e.query), ['new', 'old']);
      expect(entries.every((e) => e.id > 0), isTrue);
    });

    test('re-adding a query replaces it instead of duplicating', () async {
      await repository.add('daft punk');
      await repository.add('daft punk');

      final entries = await watchedEntries();
      expect(entries.map((e) => e.query), ['daft punk']);
    });

    test('history stays capped at ten most recent queries', () async {
      for (var i = 0; i < 11; i++) {
        await repository.add('q$i');
      }

      final entries = await watchedEntries();
      expect(entries, hasLength(10));
      expect(entries.first.query, 'q10');
      expect(entries.last.query, 'q1');
    });
  });
}
