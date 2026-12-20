import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Monotonic signal that library playlist contents changed.
///
/// Neutral seam between writers (player like toggle, play-history record)
/// and playlist consumers, mirroring 'cacheRevisionProvider': writers bump
/// this instead of invalidating library/home providers directly, and
/// consumers watch it so they recompute after each relevant change.
/// The like writer bumps only after its database write succeeds; the
/// play-history writer bumps after its record attempt (see
/// 'PlayHistoryRecorder'), preserving the previous invalidation timing.
final libraryRevisionProvider = StateProvider<int>((ref) => 0);
