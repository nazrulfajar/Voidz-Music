import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_service.dart';
import '../../../../shared/providers/track_repository_provider.dart';
import '../../../../shared/domain/entities/track.dart';
import '../../../../shared/providers/mix_history_provider.dart';
import '../../di/genre_providers.dart';
import '../../domain/entities/daily_mix.dart';
import '../../domain/genre_profile.dart';

const _mixLimit = 8;

// Never send arbitrary MediaStore metadata in a search query.
const _searchGenres = {
  'pop',
  'rock',
  'jazz',
  'dangdut',
  'hip-hop',
  'j-pop',
  'r&b',
  'blues',
  'metal',
  'classical',
  'country',
  'electronic',
  'rap',
  'indie',
  'reggae',
  'k-pop',
  'alternative rock',
  'pop punk',
  'acoustic',
  'soul',
  'folk',
  'dance',
};

typedef _Profile = ({Map<String, String> genres, List<String> preferences});

final _profileProvider = FutureProvider.autoDispose<_Profile>((ref) async {
  final api = ref.watch(apiServiceProvider);
  final load = ref.watch(genreLoaderProvider);
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), () {
    ref.invalidate(mixHistoryProvider);
  });
  ref.onDispose(timer.cancel);
  final plays = await ref.watch(mixHistoryProvider.future);
  if (plays.isEmpty) {
    return (genres: const <String, String>{}, preferences: const <String>[]);
  }
  final genres = await load(api, plays.map((play) => play.sourceId));
  return (genres: genres, preferences: preferredGenres(plays, genres, now));
});

final moodMixProvider = FutureProvider.autoDispose
    .family<DailyMix, DailyMixMood>((ref, mood) async {
  final api = ref.watch(apiServiceProvider);
  final repository = ref.read(trackRepositoryProvider);
  final link = ref.keepAlive();
  var cached = false;
  try {
    final profile = await ref.watch(_profileProvider.future);
    final preferred = profile.preferences
        .map((g) => g.toLowerCase())
        .where(_searchGenres.contains)
        .firstOrNull;

    Future<List<Track>> search(String query) async {
      try {
        final results = await api.search(query, limit: _mixLimit);
        return results.map(Track.fromSearchResult).toList();
      } catch (error) {
        if (error is DioException && CancelToken.isCancel(error)) rethrow;
        return [];
      }
    }

    final tracks = preferred == null
        ? <Track>[]
        : await search('${mood.label} $preferred');
    if (tracks.map((t) => t.sourceId).toSet().length < _mixLimit) {
      tracks.addAll(await search(mood.label));
    }
    if (tracks.isEmpty) {
      final result = await repository.getQuickPicksTracks(limit: _mixLimit);
      tracks.addAll(result.fold((_) => const <Track>[], (songs) => songs));
    } else {
      cached = true;
    }
    final ranked = rankMixTracks(tracks, profile.genres, profile.preferences);
    return DailyMix.fromTracks(mood, ranked);
  } finally {
    if (!cached) link.close();
  }
});
