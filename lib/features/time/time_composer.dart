part of 'time_panel.dart';

const _presetMinutes = {'5m': 5, '10m': 10, '25m': 25, '1h': 60};

/// One step up or down from [minutes], snapped to the step: 1 minute below
/// ten, 5 below an hour, then 15.
int nudgeMinutes(int minutes, int direction) {
  final edge = direction > 0 ? minutes : minutes - 1;
  final step = edge < 10
      ? 1
      : edge < 60
      ? 5
      : 15;
  final next = direction > 0
      ? (minutes ~/ step + 1) * step
      : ((minutes - 1) ~/ step) * step;
  return next.clamp(1, 99 * 60);
}

/// The new-countdown hero: a duration to adjust, unless the text sets a time.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.input,
    required this.inputFocus,
    required this.value,
    required this.caption,
    required this.minutes,
    required this.timed,
    required this.alarm,
    required this.ring,
    required this.onChanged,
    required this.onStart,
    required this.onNudge,
    required this.onPreset,
    required this.onToggleRing,
  });

  final TextEditingController input;
  final FocusNode inputFocus;
  final String value;
  final String caption;
  final int minutes;

  /// The text carries its own time, so the duration controls rest.
  final bool timed;
  final bool alarm;
  final bool ring;
  final ValueChanged<String> onChanged;
  final VoidCallback onStart;
  final ValueChanged<int> onNudge;
  final ValueChanged<int> onPreset;
  final VoidCallback onToggleRing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final on = colors.onPrimaryContainer;
    Widget nudge(IconData icon, String label, int direction) =>
        IconButton.filledTonal(
          tooltip: label,
          onPressed: timed || (direction < 0 && minutes <= 1)
              ? null
              : () => onNudge(direction),
          icon: Icon(icon),
          style: roundIconStyle(44),
        );
    final border = OutlineInputBorder(
      borderRadius: .circular(24),
      borderSide: .none,
    );
    return Container(
      padding: const .all(16),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: .circular(28),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              nudge(Icons.remove_rounded, l10n.shorter, -1),
              Expanded(
                child: Listener(
                  onPointerSignal: (event) {
                    if (timed ||
                        event is! PointerScrollEvent ||
                        event.scrollDelta.dy == 0) {
                      return;
                    }
                    final direction = event.scrollDelta.dy < 0 ? 1 : -1;
                    if (direction > 0 || minutes > 1) onNudge(direction);
                  },
                  // The time leads; when it ends follows closely, quieter.
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      FittedBox(
                        fit: .scaleDown,
                        child: TimeText(
                          value,
                          alignment: .center,
                          style: theme.textTheme.displayLarge!.copyWith(
                            color: on,
                            fontSize: 56,
                            height: 1.05,
                            fontWeight: .w500,
                          ),
                        ),
                      ),
                      Text(
                        caption,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: on.withValues(alpha: .72),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              nudge(Icons.add_rounded, l10n.longer, 1),
            ],
          ),
          Wrap(
            alignment: .center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final MapEntry(key: label, value: preset)
                  in _presetMinutes.entries)
                FilledButton(
                  onPressed: timed ? null : () => onPreset(preset),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const .symmetric(horizontal: 16),
                    tapTargetSize: .shrinkWrap,
                    visualDensity: .compact,
                    backgroundColor: !timed && preset == minutes
                        ? colors.primary
                        : colors.secondaryContainer,
                    foregroundColor: !timed && preset == minutes
                        ? colors.onPrimary
                        : colors.onSecondaryContainer,
                  ),
                  child: Text(label),
                ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: input,
                  focusNode: inputFocus,
                  maxLength: 240,
                  textInputAction: .done,
                  onChanged: onChanged,
                  // Keep focus in the input after adding.
                  onEditingComplete: () {},
                  onSubmitted: (_) => onStart(),
                  // Focus moves on a completed click, not on pointer down:
                  // holding a row must not switch the key hints.
                  onTapOutside: (_) {},
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: l10n.labelOr1530,
                    // Smaller than typed text, so the hint fits beside the
                    // ring and start buttons.
                    hintStyle: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: colors.onSurfaceVariant),
                    filled: true,
                    fillColor: colors.surfaceContainerHighest,
                    contentPadding: const .symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    border: border,
                    enabledBorder: border,
                    focusedBorder: border.copyWith(
                      borderSide: BorderSide(color: colors.primary, width: 1.5),
                    ),
                  ),
                ),
              ),
              // The pointer path to Tab's ring or notify switch.
              IconButton.filledTonal(
                tooltip: ring ? l10n.rings : l10n.notifies,
                isSelected: ring,
                onPressed: onToggleRing,
                icon: const Icon(Icons.notifications_none_rounded),
                selectedIcon: const Icon(Icons.notifications_active_rounded),
                style: roundIconStyle(48),
              ),
              // Icon-only, so the input keeps room for its hint; Enter is the
              // keyboard path and its hint names the action.
              IconButton.filled(
                tooltip: alarm ? l10n.setLabel : l10n.start,
                onPressed: onStart,
                icon: Icon(
                  alarm ? Icons.alarm_add_rounded : Icons.play_arrow_rounded,
                ),
                style: roundIconStyle(48),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
