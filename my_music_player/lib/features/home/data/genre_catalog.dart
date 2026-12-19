import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import '../../../../core/network/api_service.dart';

/// MediaStore bridge implemented by the Android host.
const _mediaChannel = MethodChannel('io.github.nazrulfajar.voidzmusic/media');

/// Fixed, generic categories.
///
/// These labels are the only strings sent to search. History IDs, paths and
/// local tags never leave the device for classification.
const _categories = <String>[
  'Pop',
  'Rock',
  'Jazz',
  'Dangdut',
  'Hip Hop',
  'R&B',
  'Blues',
  'Metal',
];

const _maxLocalIds = 100;
const _searchLimit = 20;
const _maxConcurrentSearches = 3;
const _catalogTimeout = Duration(seconds: 3);

/// Local track IDs are `local_<mediaId>_<hash>`; the host parses them.
bool _isLocal(String sourceId) => sourceId.startsWith('local_');

bool _isCancellation(Object error) =>
    error is DioException && CancelToken.isCancel(error);

/// Maps source IDs to genre labels for ranking and taste profiling.
///
/// Local IDs are answered by MediaStore on-device (API 30+). Streaming IDs
/// are matched against a small catalog built from generic genre searches, so
/// no history ID or local tag is ever sent out. Several genres for one ID are
/// joined with `;`. Failures degrade to whatever was collected so far; a
/// cancelled request is rethrown.
Future<Map<String, String>> loadGenreCatalog(
  ApiService api,
  Iterable<String> historyIds,
) async {
  final ids = <String>[];
  final seen = <String>{};
  for (final id in historyIds) {
    if (id.isEmpty || !seen.add(id)) continue;
    ids.add(id);
  }

  final localIds =
      ids.where(_isLocal).take(_maxLocalIds).toList(growable: false);
  final hasStreaming = ids.any((id) => !_isLocal(id));

  final catalog = <String, String>{};
  catalog.addAll(await _localGenres(localIds));
  if (hasStreaming) {
    catalog.addAll(await _streamingGenres(api));
  }
  return catalog;
}

Future<Map<String, String>> _localGenres(List<String> ids) async {
  if (ids.isEmpty) return const {};
  try {
    final genres =
        await _mediaChannel.invokeMapMethod<String, String>('queryGenres', ids);
    if (genres == null || genres.isEmpty) return const {};
    final requested = ids.toSet();
    final matched = <String, String>{};
    for (final entry in genres.entries) {
      if (!requested.contains(entry.key)) continue;
      final genre = entry.value.trim();
      if (genre.isEmpty) continue;
      matched[entry.key] = genre;
    }
    return matched;
  } on MissingPluginException {
    return const {};
  } on PlatformException {
    return const {};
  } catch (_) {
    return const {};
  }
}

Future<Map<String, String>> _streamingGenres(ApiService api) async {
  final genres = <String, Set<String>>{};
  final queue = List<String>.of(_categories);
  var stopped = false;

  Future<void> worker() async {
    while (!stopped && queue.isNotEmpty) {
      final label = queue.removeAt(0);
      try {
        final results = await api.search(label, limit: _searchLimit);
        for (final result in results) {
          if (result.sourceId.isEmpty) continue;
          genres.putIfAbsent(result.sourceId, () => <String>{}).add(label);
        }
      } catch (error) {
        if (_isCancellation(error)) rethrow;
        // A failed category simply contributes nothing.
      }
    }
  }

  try {
    await Future.wait(
      List.generate(_maxConcurrentSearches, (_) => worker()),
      eagerError: true,
    ).timeout(_catalogTimeout);
  } on TimeoutException {
    // Keep the partial catalog collected so far.
  } finally {
    stopped = true;
  }

  return {
    for (final entry in genres.entries)
      entry.key: (entry.value.toList()..sort()).join(';'),
  };
}
