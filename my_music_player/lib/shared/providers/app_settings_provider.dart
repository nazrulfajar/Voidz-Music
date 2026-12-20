import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/app_settings.dart';

/// The single provider identity for the read-only [AppSettings]
/// snapshot.
///
/// Unbound by default, like `trackRepositoryProvider`: the
/// composition root overrides it to watch the one existing typed
/// settings repository stream, so readers see the identical
/// snapshots with no second stream subscription and no write
/// surface. The settings write controller stays private to the
/// settings feature.
final appSettingsProvider = StreamProvider<AppSettings>((ref) {
  throw UnimplementedError(
    'appSettingsProvider must be overridden in the composition root',
  );
}, retry: (retryCount, error) => null);
