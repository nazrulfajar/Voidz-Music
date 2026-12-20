import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef MixPlay = ({String sourceId, DateTime playedAt});

/// The library supplies the history reader at startup.
final mixHistoryProvider =
    FutureProvider.autoDispose<List<MixPlay>>((ref) async => const []);
