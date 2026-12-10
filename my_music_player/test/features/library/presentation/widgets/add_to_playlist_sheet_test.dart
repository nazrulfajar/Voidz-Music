import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/constants/enums.dart';
import 'package:my_music_player/core/errors/failures.dart';
import 'package:my_music_player/core/theme/app_radius.dart';
import 'package:my_music_player/features/library/di/library_providers.dart';
import 'package:my_music_player/features/library/domain/entities/playlist.dart';
import 'package:my_music_player/features/library/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:my_music_player/shared/domain/entities/track.dart';

import '../../../../helpers/pump_app.dart';
import '../../../player/presentation/providers/fakes.dart';

const _track = Track(
  sourceId: 't1',
  title: 'Song',
  artist: 'Artist',
  durationMs: 1000,
  source: TrackSource.local,
);

final _now = DateTime(2026, 12, 10);

Playlist _playlist({required String name, bool isSystem = false}) {
  return Playlist(
    name: name,
    isSystem: isSystem,
    createdAt: _now,
    updatedAt: _now,
  );
}

/// Serves only the system playlists, so the sheet shows its empty state.
class _SheetPlaylistRepository extends FakePlaylistRepository {
  @override
  Future<Either<Failure, Playlist>> getVirtualPlaylist(String virtualId) async {
    return Right(_playlist(name: virtualId, isSystem: true));
  }
}

class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showAddToPlaylistSheet(context, track: _track),
          child: const Text('open'),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('keeps the T10 sheet geometry and the empty-state actions',
      (tester) async {
    await pumpApp(
      tester,
      const _Host(),
      overrides: [
        playlistRepositoryProvider.overrideWithValue(
          _SheetPlaylistRepository(),
        ),
      ],
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Add to Playlist'), findsOneWidget);
    // T10: a 32x4 drag handle and a 24dp top radius.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.constraints ==
                const BoxConstraints.tightFor(width: 32, height: 4),
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((widget) {
        if (widget is! Container) return false;
        final decoration = widget.decoration;
        return decoration is BoxDecoration &&
            decoration.borderRadius ==
                const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.xxxl),
                );
      }),
      findsOneWidget,
    );
    expect(find.text('No custom playlists found.'), findsOneWidget);
    expect(find.text('Create New Playlist'), findsOneWidget);
  });
}
