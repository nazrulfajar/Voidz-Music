import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Monotonic signal that the persisted cache contents changed.
///
/// Neutral seam between the cache writer and cache consumers: the writer
/// bumps this only after its database write commits, and consumers (e.g.
/// the downloaded-tracks list) watch it instead of being invalidated by
/// the writer directly. Failed or cancelled writes must not bump it.
final cacheRevisionProvider = StateProvider<int>((ref) => 0);
