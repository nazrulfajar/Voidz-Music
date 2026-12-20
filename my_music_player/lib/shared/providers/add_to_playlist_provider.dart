import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/track.dart';

/// Typed seam for opening the library-owned add-to-playlist sheet.
///
/// The composition root (main.dart) binds this provider to the library
/// launcher with overrideWithValue, alongside the other root overrides.
/// Screens in other features read it instead of importing the library
/// sheet. Until bound (isolated widget harnesses) it is null, so callers
/// pass a null action and the menu entry — or the whole overflow trigger
/// when it is the only action — stays absent instead of a no-op.
typedef AddToPlaylistLauncher = void Function(
  BuildContext context, {
  Track? track,
  List<Track>? tracks,
});

/// Unbound by default; see [AddToPlaylistLauncher]. Optional-capability
/// policy: a null launcher means callers hide the entry entirely, and
/// production must bind one (the composition root in main.dart does);
/// unbound is only for isolated widget harnesses.
final addToPlaylistLauncherProvider =
    Provider<AddToPlaylistLauncher?>((ref) => null);
