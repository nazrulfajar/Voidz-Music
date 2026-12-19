import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/track.dart';

typedef CollectionPlaylistAction = void Function(BuildContext, List<Track>);

final collectionPlaylistActionProvider = Provider<CollectionPlaylistAction>(
  (ref) => throw StateError('Playlist action must be configured at startup'),
);

/// Keep the selection stable if the source refreshes behind the sheet.
void showCollectionPlaylistAction(BuildContext context, List<Track> tracks) {
  if (tracks.isEmpty) return;
  final container = ProviderScope.containerOf(context, listen: false);
  container.read(collectionPlaylistActionProvider)(
    context,
    List<Track>.unmodifiable(tracks),
  );
}
