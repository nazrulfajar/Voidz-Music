import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Monotonic signal that a play-history record attempt finished.
///
/// Neutral seam between the play-history recorder and history consumers
/// (recently played, quick picks), mirroring 'cacheRevisionProvider':
/// the recorder bumps this at the same point it previously invalidated
/// its consumers directly - after the history attempt, including a
/// logged failure - so timing and scope are unchanged. A like toggle
/// must not bump this.
final playHistoryRevisionProvider = StateProvider<int>((ref) => 0);
