import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/features/library/data/repositories/playlist_repository_impl.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/domain/failures/playlist_failures.dart';
import 'package:my_music_player/features/library/presentation/widgets/create_playlist_dialog.dart';

import '../../../../helpers/pump_app.dart';
import '../../../player/presentation/providers/fakes.dart';

/// Repository whose unique name index rejects a duplicate.
class _DuplicatePlaylistRepository extends FakePlaylistRepository {
  @override
  Future<Either<Failure, Playlist>> createPlaylist(
    String name, {
    String? description,
  }) async {
    return Left(PlaylistNameExistsFailure(name));
  }
}

class _Host extends ConsumerWidget {
  const _Host();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showCreatePlaylistDialog(context, ref),
          child: const Text('open'),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('duplicate playlist name shows a clear localized message',
      (tester) async {
    await pumpApp(
      tester,
      const _Host(),
      overrides: [
        playlistRepositoryProvider
            .overrideWithValue(_DuplicatePlaylistRepository()),
      ],
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Roadtrip');
    await tester.tap(find.widgetWithText(TextButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining('Roadtrip'), findsWidgets);
    expect(find.textContaining('already exists'), findsOneWidget);
  });
}
