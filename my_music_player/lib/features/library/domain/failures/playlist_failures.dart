import '../../../../core/errors/failures.dart';

/// A playlist name collided with the unique name index.
///
/// The create/rename dialogs read [name] to show the localized duplicate
/// message, so the collision stays a typed failure instead of a string.
class PlaylistNameExistsFailure extends Failure {
  const PlaylistNameExistsFailure(this.name)
      : super('Playlist "$name" already exists');

  final String name;
}
