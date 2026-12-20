import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/repositories/track_repository.dart';

/// The single provider identity for [TrackRepository].
///
/// The composition root overrides this with an Isar-backed instance.
final trackRepositoryProvider = Provider<TrackRepository>((ref) {
  throw UnimplementedError(
    'trackRepositoryProvider must be overridden with Isar instance',
  );
});
