import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_music_player/core/network/api_service.dart';
import 'package:my_music_player/core/network/track_search_result.dart';
import 'package:my_music_player/features/home/data/genre_catalog.dart';

class _MockApiService extends Mock implements ApiService {}

const _mediaChannel = MethodChannel('io.github.nazrulfajar.voidzmusic/media');

TrackSearchResult _result(String sourceId) => TrackSearchResult(
      sourceId: sourceId,
      title: sourceId,
      durationMs: 1000,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockApiService api;

  setUp(() {
    api = _MockApiService();
    when(() => api.search(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => const <TrackSearchResult>[]);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, null);
  });

  void mockMediaChannel(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, handler);
  }

  group('local MediaStore genres', () {
    test('queries deduplicated local ids and keeps exact matches', () async {
      final calls = <MethodCall>[];
      mockMediaChannel((call) async {
        calls.add(call);
        return {
          'local_1_2': 'Jazz',
          'local_3_4': 'Rock',
          'local_9_9': 'Pop',
        };
      });

      final genres = await loadGenreCatalog(
        api,
        ['local_1_2', 'local_1_2', 'local_3_4'],
      );

      expect(calls, hasLength(1));
      expect(calls.single.method, 'queryGenres');
      expect(calls.single.arguments, ['local_1_2', 'local_3_4']);
      expect(genres, {'local_1_2': 'Jazz', 'local_3_4': 'Rock'});
      verifyNever(() => api.search(any(), limit: any(named: 'limit')));
    });

    test('caps the channel request at 100 ids', () async {
      final calls = <MethodCall>[];
      mockMediaChannel((call) async {
        calls.add(call);
        return <String, String>{};
      });
      final ids = [for (var i = 0; i < 120; i++) 'local_${i}_$i'];

      await loadGenreCatalog(api, ids);

      final sent = (calls.single.arguments as List<Object?>).cast<String>();
      expect(sent, hasLength(100));
      expect(sent.first, 'local_0_0');
      expect(sent.last, 'local_99_99');
    });

    test('returns nothing when the channel is missing', () async {
      final genres = await loadGenreCatalog(api, ['local_1_2']);

      expect(genres, isEmpty);
    });

    test('returns nothing when the channel fails', () async {
      mockMediaChannel((call) async {
        throw PlatformException(code: 'unavailable');
      });

      final genres = await loadGenreCatalog(api, ['local_1_2']);

      expect(genres, isEmpty);
    });
  });

  group('streaming catalog', () {
    test('searches only fixed general categories', () async {
      final queries = <String>[];
      when(() => api.search(any(), limit: any(named: 'limit')))
          .thenAnswer((invocation) async {
        queries.add(invocation.positionalArguments.first as String);
        return const <TrackSearchResult>[];
      });

      await loadGenreCatalog(api, ['vid_history', 'local_1_2']);

      expect(queries.length, inInclusiveRange(6, 8));
      expect(queries.toSet(), containsAll(['Jazz', 'Rock', 'Pop', 'Dangdut']));
      for (final query in queries) {
        expect(query, isNot(contains('vid_history')));
        expect(query, isNot(contains('local_1_2')));
      }
      for (final query in queries.toSet()) {
        verify(() => api.search(query, limit: 20)).called(1);
      }
    });

    test('maps candidate ids and merges genres with a semicolon', () async {
      when(() => api.search(any(), limit: any(named: 'limit')))
          .thenAnswer((invocation) async {
        final label = invocation.positionalArguments.first as String;
        return [_result('vid_shared'), _result('vid_$label')];
      });

      final genres = await loadGenreCatalog(api, ['vid_history']);

      final shared = genres['vid_shared']!.split(';');
      expect(shared, hasLength(8));
      expect(shared.toSet(), hasLength(8));
      expect(genres['vid_Jazz'], 'Jazz');
      expect(genres['vid_Pop'], 'Pop');
      expect(genres['vid_history'], isNull);
    });

    test('limits concurrent searches', () async {
      var active = 0;
      var peak = 0;
      when(() => api.search(any(), limit: any(named: 'limit')))
          .thenAnswer((_) async {
        active++;
        if (active > peak) peak = active;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        active--;
        return const <TrackSearchResult>[];
      });

      await loadGenreCatalog(api, ['vid_history']);

      expect(peak, lessThanOrEqualTo(3));
      expect(peak, greaterThan(1));
    });

    test('keeps local genres when searches fail', () async {
      mockMediaChannel((call) async => {'local_1_2': 'Dangdut'});
      when(() => api.search(any(), limit: any(named: 'limit')))
          .thenThrow(Exception('offline'));

      final genres = await loadGenreCatalog(
        api,
        ['local_1_2', 'vid_history'],
      );

      expect(genres, {'local_1_2': 'Dangdut'});
    });

    test('rethrows a cancelled search', () async {
      when(() => api.search(any(), limit: any(named: 'limit'))).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/search'),
          type: DioExceptionType.cancel,
        ),
      );

      await expectLater(
        loadGenreCatalog(api, ['vid_history']),
        throwsA(isA<DioException>()),
      );
    });

    testWidgets('returns the partial catalog after the total timeout',
        (tester) async {
      final gate = Completer<List<TrackSearchResult>>();
      when(() => api.search(any(), limit: any(named: 'limit')))
          .thenAnswer((_) => gate.future);

      final pending = loadGenreCatalog(api, ['vid_history']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      final genres = await pending;

      expect(genres, isEmpty);

      gate.complete(const <TrackSearchResult>[]);
      await tester.pump();
    });
  });
}
