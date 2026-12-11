import 'package:isar/isar.dart';

part 'play_history_model.g.dart';

/// Play-history Isar row.
///
/// Lives in shared/data (like TrackModel): the row is the shared
/// persistence seam registered at the composition root and written by
/// the library playlist repository, so feature-owned placement would
/// force a cross-feature import.

@collection
class PlayHistoryModel {
  Id id = Isar.autoIncrement;

  @Index()
  late String trackSourceId;

  @Index()
  late DateTime playedAt;
}
