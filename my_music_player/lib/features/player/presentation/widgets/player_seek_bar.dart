import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../l10n/app_localizations.dart';
import '../providers/player_controller.dart';
import '../providers/player_progress_provider.dart';

/// Seek slider and time labels.
///
/// Lives in its own consumer so position ticks rebuild only this strip, and
/// keeps the thumb under the finger while dragging: the engine is only seeked
/// once, on release.
class PlayerSeekBar extends ConsumerStatefulWidget {
  const PlayerSeekBar({super.key, required this.tokens});

  final AppColorTokens tokens;

  @override
  ConsumerState<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends ConsumerState<PlayerSeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = widget.tokens;
    final playback = ref.watch(playerProgressProvider);
    final livePosition = playback.position;
    final duration = playback.duration;
    final maxMs =
        duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final position = _dragValue != null
        ? Duration(milliseconds: _dragValue!.toInt())
        : livePosition;

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: tokens.accent,
            inactiveTrackColor: tokens.track,
            thumbColor: tokens.accent,
            trackHeight: 5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: SizedBox(
            // 48dp touch target, matching PlayerScreen secondary controls.
            height: 48,
            child: MergeSemantics(
              child: Semantics(
                label: l10n.playerSeekPosition,
                child: Slider(
                  padding: EdgeInsets.zero,
                  value: (_dragValue ?? livePosition.inMilliseconds.toDouble())
                      .clamp(0.0, maxMs),
                  max: maxMs,
                  semanticFormatterCallback: (value) {
                    final current = formatClockDuration(
                      Duration(milliseconds: value.toInt()),
                    );
                    final total = formatClockDuration(duration);
                    return '$current / $total';
                  },
                  onChanged: (value) {
                    setState(() => _dragValue = value);
                  },
                  onChangeEnd: (value) {
                    ref
                        .read(playerControllerProvider.notifier)
                        .seek(Duration(milliseconds: value.toInt()));
                    setState(() => _dragValue = null);
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.space1),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatClockDuration(position),
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: tokens.textSecondary),
            ),
            Text(
              formatClockDuration(duration),
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: tokens.textSecondary),
            ),
          ],
        ),
      ],
    );
  }
}
