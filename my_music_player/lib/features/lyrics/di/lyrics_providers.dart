import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/providers/isar_provider.dart';
import '../data/repositories/lyrics_repository_impl.dart';
import '../domain/repositories/lyrics_repository.dart';

/// Dependency-injection surface for the lyrics feature.
final lyricsRepositoryProvider = Provider<LyricsRepository>((ref) {
  return LyricsRepositoryImpl(
    cache: IsarLyricsCacheStore(ref.watch(isarProvider)),
    dio: ref.watch(dioProvider),
  );
});
